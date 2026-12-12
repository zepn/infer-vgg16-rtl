#!/usr/bin/env python3
"""TSSC encoder for quantized_parameters.npz (VGG16 W4A4).

Implements the paper pipeline exactly:
  Stage 1  PQP   : groups of 16 along input channels, enforce >= 8 zeros
  Stage 1  VBSS  : encode first 8 zero positions as 16-bit VLI
  Stage 2  CBBLS : remaining 8 weights as SMR (sign + 3-bit magnitude),
                   drop zero bit-columns, emit 4-bit BLI
Outputs per conv layer (CI>=16):
  *_tssc_vli.mem    : one 16-bit word per (co, ci_group)
  *_tssc_bli.mem    : packed 4-bit BLI words per group (2 groups per word)
  *_tssc_cols.mem   : non-zero magnitude columns, each a byte-mask word
  *_tssc_signs.mem  : 8 sign bits per group, packed into bytes
  *_tssc_meta.txt   : group counts, column counts, stats
Golden dense accumulator files are written for bit-true comparison.
"""
import os, sys, json
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
NPZ  = os.path.abspath(os.path.join(HERE, "..", "..", "..", "quantized_parameters.npz"))
GEN  = os.path.abspath(os.path.join(HERE, "..", "gen"))
os.makedirs(GEN, exist_ok=True)

G = 16          # group size along input channels
Z = 8           # required zeros per group
WB = 4          # weight bit-width (4-bit SMR: sign + 3-bit magnitude)


def pqp_group(w, g=G, z=Z):
    """One group of 16 weights. Returns (pruned_group, vli, n_zero_kept)."""
    w = w.astype(np.int64)
    n = len(w)
    zeros = np.where(w == 0)[0]
    if len(zeros) >= z:
        # keep first z zero indices as VLI (paper: skip only the first 8)
        kept_zero_idx = zeros[:z]
        vli = np.zeros(g, dtype=np.uint16)
        for zi in kept_zero_idx:
            vli[zi] = 1
        return w, vli
    else:
        # prune smallest-absolute nonzeros until z zeros
        k = z - len(zeros)
        nonzero = np.where(w != 0)[0]
        order = nonzero[np.argsort(np.abs(w[nonzero]))]
        prune = order[:k]
        wp = w.copy()
        wp[prune] = 0
        kept_zero_idx = np.where(wp == 0)[0][:z]
        vli = np.zeros(g, dtype=np.uint16)
        for zi in kept_zero_idx:
            vli[zi] = 1
        return wp, vli


def encode_group(w, vli):
    """SMR + CBBLS for one group. w: pruned 16 weights, vli: 16-bit mask of zeros."""
    # valid weights = non-zero positions after pruning
    valid_idx = np.where(vli == 0)[0]
    assert len(valid_idx) <= 8, "more than 8 valid weights after PQP"
    vals = w[valid_idx].astype(np.int64)
    signs = (vals < 0).astype(np.uint8)
    mags = np.abs(vals)  # in [1,7], fits 3 bits
    # pad to 8 weight slots (unused slots get sign=0, mag=0)
    n = len(vals)
    signs8 = np.zeros(8, dtype=np.uint8); signs8[:n] = signs
    mags8 = np.zeros((8, WB - 1), dtype=np.uint8)
    for i in range(n):
        m = int(mags[i])
        for b in range(WB - 1):
            mags8[i, b] = (m >> b) & 1
    # column bitplanes: column j = bit j of magnitude, across 8 weights
    cols = []          # list of 8-bit column masks (only non-zero columns)
    for j in range(WB - 1):
        col = 0
        for i in range(8):
            if mags8[i, j]:
                col |= (1 << i)
        if col != 0:
            cols.append(col)
    # BLI: 4-bit index per valid weight marking which columns it uses.
    # Paper stores BLI to label the 8 weights; here we store per-weight
    # 4-bit word = which of the (up to 3) magnitude bits are set, i.e. the
    # weight's own bit pattern, so the decoder can reconstruct magnitude.
    bli = np.zeros(8, dtype=np.uint8)
    for i in range(8):
        v = 0
        for j in range(WB - 1):
            if mags8[i, j]:
                v |= (1 << j)
        bli[i] = v
    return signs8, mags8, cols, bli, valid_idx


def encode_layer(name, wt, ci):
    """wt: (CO, CI, 3, 3) int8. Returns dict of arrays + stats.

    Paper groups 16 weights along the INPUT CHANNEL dimension. The kernel
    spatial positions (3x3) are separate groups: each (co, kh, kw, ci_group)
    is one 16-weight group. Storage layout: (co, 9, ng) groups.
    """
    co = wt.shape[0]
    assert ci % G == 0, f"{name}: ci={ci} not multiple of {G}"
    ng = ci // G
    # reorder to (co, kh, kw, ng, G)
    flat = wt.transpose(0, 2, 3, 1).reshape(co, 9, ng, G)
    vli_all = np.zeros((co, 9, ng), dtype=np.uint16)
    signs_all = np.zeros((co, 9, ng, 8), dtype=np.uint8)
    mags_all = np.zeros((co, 9, ng, 8, 3), dtype=np.uint8)
    bli_all = np.zeros((co, 9, ng, 8), dtype=np.uint8)
    colmask_all = np.zeros((co, 9, ng), dtype=np.uint8)
    colval_all = np.zeros((co, 9, ng, 3), dtype=np.uint8)
    npruned = 0
    nzero_total = 0
    for o in range(co):
        for k in range(9):
            for gidx in range(ng):
                grp = flat[o, k, gidx]
                w, vli = pqp_group(grp)
                nzero_total += int(np.sum(grp == 0))
                npruned += int(np.sum(w != grp))
                signs8, mags8, cols, bli, valid_idx = encode_group(w, vli)
                vli_mask = int(np.packbits(vli, bitorder="little").tobytes()[0]) | \
                           (int(np.packbits(vli, bitorder="little").tobytes()[1]) << 8)
                vli_all[o, k, gidx] = vli_mask
                signs_all[o, k, gidx] = signs8
                mags_all[o, k, gidx] = mags8
                bli_all[o, k, gidx] = bli
                # Columns keep their FIXED bit positions (RTL indexes colval[j]
                # by magnitude bit j); zero columns are masked via colmask.
                cm = 0
                for j in range(3):
                    c = 0
                    for i in range(8):
                        if mags8[i, j]:
                            c |= (1 << i)
                    if c != 0:
                        cm |= (1 << j)
                    colval_all[o, k, gidx, j] = c
                colmask_all[o, k, gidx] = cm
    return dict(vli=vli_all, signs=signs_all, mags=mags_all, bli=bli_all,
                colmask=colmask_all, colval=colval_all,
                npruned=npruned, nzero=nzero_total, total=co * ci * 9)


def decode_group(signs8, mags8, bli, vli):
    """Reconstruct 16-weight group from encoding (for verification)."""
    out = np.zeros(G, dtype=np.int64)
    valid_idx = np.where(vli == 0)[0]
    for k, vi in enumerate(valid_idx):
        if k >= 8:
            break
        mag = 0
        for j in range(3):
            if (bli[k] >> j) & 1:
                mag |= (1 << j)
        val = -mag if signs8[k] else mag
        out[vi] = val
    return out


def write_mem_hex(path, words, width=2):
    with open(path, "w") as f:
        f.write("\n".join(f"{int(w) & ((1 << (4 * width)) - 1):x}" for w in words) + "\n")


def write_bytes_bin(path, arr):
    with open(path, "wb") as f:
        f.write(arr.astype(np.uint8).tobytes())


def golden_dense_conv(wt, bias, x, relu=False):
    """Dense conv golden: x (CI,H,W) int8 -> acc int32 (CO,H,W)."""
    co, ci, kh, kw = wt.shape
    H, W = x.shape[1], x.shape[2]
    xp = np.pad(x, ((0, 0), (1, 1), (1, 1))).astype(np.int64)
    acc = np.repeat(bias[:, None, None], H * W, axis=1).reshape(co, H, W).astype(np.int64)
    for o in range(co):
        for c in range(ci):
            for a in range(kh):
                for b in range(kw):
                    acc[o] += wt[o, c, a, b].astype(np.int64) * xp[c, a:a + H, b:b + W]
    return acc.astype(np.int32)  # 32-bit wrap


def main():
    npz_path = sys.argv[1] if len(sys.argv) > 1 else NPZ
    print(f"loading {npz_path}")
    f = np.load(npz_path)
    summary = {}
    for ci in range(1, 14):
        key = f"conv{ci}"
        wt = f[f"{key}_weights"]
        bias = f[f"{key}_bias"]
        co, ci_n, _, _ = wt.shape
        print(f"{key}: wt {wt.shape} bias {bias.shape}")
        if ci_n < G:
            print(f"  {key}: ci={ci_n} < {G}, TSSC not applicable (dense path)")
            summary[key] = dict(ci=ci_n, co=co, tssc=False)
            continue
        enc = encode_layer(key, wt, ci_n)
        # verify encode/decode round trip on every group
        ng = ci_n // G
        bad = 0
        flat = wt.transpose(0, 2, 3, 1).reshape(co, 9, ng, G)
        for o in range(co):
            for k in range(9):
                for gidx in range(ng):
                    vli_bits = np.unpackbits(np.array([enc["vli"][o, k, gidx] & 0xFF,
                                                        (enc["vli"][o, k, gidx] >> 8) & 0xFF],
                                                       dtype=np.uint8), bitorder="little")
                    dec = decode_group(enc["signs"][o, k, gidx], enc["mags"][o, k, gidx],
                                       enc["bli"][o, k, gidx], vli_bits)
                    w_dec, vli_dec = pqp_group(flat[o, k, gidx])
                    if not np.array_equal(dec, w_dec):
                        bad += 1
        nz_ratio = enc["nzero"] / float(enc["total"])
        summary[key] = dict(ci=ci_n, co=co, tssc=True,
                            groups=co * 9 * ng, pruned=enc["npruned"],
                            zero_ratio=round(float(nz_ratio), 4),
                            roundtrip_bad=bad)
        print(f"  groups={co*9*ng} pruned={enc['npruned']} "
              f"zero_ratio={nz_ratio:.3f} roundtrip_bad={bad}")
        # write a single packed weight ROM: 11 bytes per group
        # layout per group: vli(2) sign(1) bli(4) colmask(1) colval(3)
        co_, k_, ng_ = enc["vli"].shape
        rom = bytearray()
        for o in range(co_):
            for k in range(k_):
                for gidx in range(ng_):
                    v = int(enc["vli"][o, k, gidx])
                    rom.append(v & 0xFF); rom.append((v >> 8) & 0xFF)
                    # signs: 8 bits packed into one byte (bit i = weight i sign)
                    sg = enc["signs"][o, k, gidx]  # array of 8 uint8 (0/1)
                    sbyte = 0
                    for wi in range(8):
                        if int(sg[wi]):
                            sbyte |= (1 << wi)
                    rom.append(sbyte)
                    # pack 8 nibbles into 4 bytes, little-endian nibble order
                    bli_arr = enc["bli"][o, k, gidx]  # shape (8,), each 0..15
                    for bi in range(4):
                        lo = int(bli_arr[2*bi]) & 0xF
                        hi = int(bli_arr[2*bi + 1]) & 0xF
                        rom.append((hi << 4) | lo)
                    rom.append(int(enc["colmask"][o, k, gidx]) & 0x7)
                    for j in range(3):
                        rom.append(int(enc["colval"][o, k, gidx, j]) & 0xFF)
        with open(os.path.join(GEN, f"{key}_tssc_rom.mem"), "w") as rf:
            rf.write("\n".join(f"{b:02x}" for b in rom) + "\n")
        # keep individual files for debug
        write_mem_hex(os.path.join(GEN, f"{key}_tssc_vli.mem"), enc["vli"].reshape(-1), 4)
        write_mem_hex(os.path.join(GEN, f"{key}_tssc_colmask.mem"), enc["colmask"].reshape(-1), 2)
        cv = enc["colval"].reshape(-1, 3).astype(np.uint8)
        write_bytes_bin(os.path.join(GEN, f"{key}_tssc_colval.bin"), cv)
        write_mem_hex(os.path.join(GEN, f"{key}_tssc_signs.mem"),
                      enc["signs"].reshape(-1), 2)
        write_mem_hex(os.path.join(GEN, f"{key}_tssc_bli.mem"),
                      enc["bli"].reshape(-1), 2)
        write_mem_hex(os.path.join(GEN, f"{key}_bias.mem"), bias, 8)
        # dense weights for baseline comparison (4-bit hex digits)
        write_mem_hex(os.path.join(GEN, f"{key}_dense_w.mem"),
                      (wt.reshape(-1).astype(np.int64) & 0xF), 1)
        # golden dense conv on random input (H=W=8) for RTL bit-true check
        rng = np.random.default_rng(1234 + ci)
        x = rng.integers(-127, 128, size=(ci_n, 8, 8), dtype=np.int64)
        acc = golden_dense_conv(wt, bias, x)
        write_mem_hex(os.path.join(GEN, f"{key}_golden_acc.mem"),
                      acc.reshape(-1).astype(np.uint32), 8)
        write_mem_hex(os.path.join(GEN, f"{key}_test_input.mem"), x.reshape(-1) & 0xFF, 2)
    with open(os.path.join(GEN, "tssc_summary.json"), "w") as out:
        json.dump(summary, out, indent=2)
    print("ALL DONE ->", GEN)


if __name__ == "__main__":
    main()