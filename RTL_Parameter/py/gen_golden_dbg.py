#!/usr/bin/env python3
"""Golden-model generator for PBL VGG16 RTL testbenches.

Implements exactly the formulas from quantization_metadata.json:
  acc[o]   = sum(qx*qw[o]) + qb[o]                      (32-bit wrap)
  requant  = clamp(round_half_even(acc*mult / 2^shift), lo, 127), lo=0/−127
  pool     = 2x2 stride-2 max (signed)
Run: MAMBA_ROOT_PREFIX=/tmp/mamba /tmp/micromamba run -n sim python gen_golden.py
"""
import os
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(HERE, "gen")
os.makedirs(GEN, exist_ok=True)
ROOT = os.path.dirname(os.path.dirname(HERE))  # PBL/
PARAM = os.path.join(ROOT, "RTL_Parameter", "20261207T122732547426Z")

rng = np.random.default_rng(0xDEADBEEF)


def w8(v):
    return f"{int(v) & 0xFF:02x}"


def w32(v):
    return f"{int(v) & 0xFFFFFFFF:08x}"


def w4(v):
    return f"{int(v) & 0xF:x}"


def write_mem(name, values):
    with open(os.path.join(GEN, name), "w") as f:
        f.write("\n".join(values) + "\n")
    print(f"  {name}: {len(values)} words")


# ---------------------------------------------------------------- requant ---
def requant(acc, mult, shift, relu):
    """Integer requantization per metadata (round half to even, then clamp)."""
    prod = int(acc) * int(mult)          # mult is unsigned 32-bit
    mag = abs(prod)
    if shift == 0:
        q, rem, half = mag, 0, 1         # no rounding (matches fixed RTL)
    else:
        q = mag >> shift
        rem = mag & ((1 << shift) - 1)
        half = 1 << (shift - 1)
    inc = (rem > half) or (rem == half and (q & 1))
    mag = q + (1 if inc else 0)
    res = -mag if prod < 0 else mag
    lo = 0 if relu else -127
    return max(lo, min(127, res))


# ------------------------------------------------------------ tb_requant ---
print("tb_requant vectors")
lines = []
# random vectors
for _ in range(20000):
    acc = int(rng.integers(-(2**31), 2**31))
    mult = int(rng.integers(0, 2**32))
    shift = int(rng.integers(0, 46))
    relu = int(rng.integers(0, 2))
    exp = requant(acc, mult, shift, relu)
    lines.append(f"{w32(acc)} {w32(mult)} {shift:02x} {relu} {w32(exp)}")
# targeted edges
edges = []
for shift in (0, 1, 2, 3, 5, 45):
    half = 1 << (shift - 1) if shift > 0 else 0
    for q_par in (0, 1):  # quotient even / odd -> tie behavior differs
        # acc*mult = q*2^shift + half  (exact tie)
        mult = 3
        target = (100 + q_par) * (1 << shift) + half
        acc = target // 3
        if abs(acc) >= 2**31:
            continue
        for relu in (0, 1):
            edges.append((acc, mult, shift, relu))
# clamp boundaries
edges += [
    (2**31 - 1, 2**32 - 1, 0, 1),    # huge positive -> 127
    (-(2**31), 2**32 - 1, 0, 0),     # huge negative -> -127
    (-(2**31), 2**32 - 1, 0, 1),     # huge negative, relu -> 0
    (0, 12345, 7, 0),                # zero
    (42, 0, 5, 0),                   # mult=0 -> 0
    (42, 0, 5, 1),
    (1, 1, 0, 0),                    # shift=0 odd -> unchanged
    (2, 1, 0, 0),                    # shift=0 even -> unchanged
    (100, 1, 0, 1),
]
for acc, mult, shift, relu in edges:
    exp = requant(acc, mult, shift, relu)
    lines.append(f"{w32(acc)} {w32(mult)} {shift:02x} {relu} {w32(exp)}")
write_mem("requant_vectors.txt", lines)


# ------------------------------------------------------------- tb_conv -----
print("tb_conv small synthetic")
CI, CO, H, W = 3, 4, 6, 6
xin = rng.integers(-127, 128, size=(CI, H, W), dtype=np.int64)
wt = rng.integers(-8, 8, size=(CO, CI, 3, 3), dtype=np.int64)   # 4-bit signed
bias = rng.integers(-1000, 1001, size=CO, dtype=np.int64)
xp = np.pad(xin, ((0, 0), (1, 1), (1, 1)))
acc = np.repeat(bias[:, None, None], H * W, axis=1).reshape(CO, H, W)
for o in range(CO):
    for ci in range(CI):
        for kh in range(3):
            for kw in range(3):
                acc[o] += wt[o, ci, kh, kw] * xp[ci, kh:kh + H, kw:kw + W]
write_mem("conv_small_input.mem", [w8(v) for v in xin.reshape(-1)])
write_mem("conv_small_weights.mem", [w4(v) for v in wt.reshape(-1)])
write_mem("conv_small_bias.mem", [w32(v) for v in bias])
write_mem("conv_small_golden.mem", [w32(v) for v in acc.ravel()])

print("tb_conv real conv1 weights (numpy golden)")
# real weights: 4-bit hex digits, sign-extend
raw = [l.strip() for l in open(os.path.join(PARAM, "conv1_weights.mem")) if l.strip()]
assert len(raw) == 64 * 3 * 3 * 3, len(raw)
wt1 = np.array([int(c, 16) - 16 if int(c, 16) >= 8 else int(c, 16) for c in raw],
               dtype=np.int64).reshape(64, 3, 3, 3)
raw = [l.strip() for l in open(os.path.join(PARAM, "conv1_bias.mem")) if l.strip()]
assert len(raw) == 64
b1 = np.array([int(c, 16) for c in raw], dtype=np.int64)
b1 = np.array([v - (1 << 32) if v >= (1 << 31) else v for v in b1], dtype=np.int64)
H1 = W1 = 224
xin1 = rng.integers(-127, 128, size=(3, H1, W1), dtype=np.int64)
xp1 = np.pad(xin1, ((0, 0), (1, 1), (1, 1)))
out1 = np.empty((64, H1, W1), dtype=np.int32)
for o in range(64):
    a = np.full((H1, W1), b1[o], dtype=np.int64)
    for ci in range(3):
        for kh in range(3):
            for kw in range(3):
                a += wt1[o, ci, kh, kw] * xp1[ci, kh:kh + H1, kw:kw + W1]
    out1[o] = a.astype(np.int32)  # 32-bit wrap, matches RTL
write_mem("conv1_input.mem", [w8(v) for v in xin1.reshape(-1)])
write_mem("conv1_golden.mem", [w32(v) for v in out1.ravel()])

# --------------------------------------------------------------- tb_pool ---
print("tb_pool")
PH, PW = 8, 10
pin = rng.integers(-127, 128, size=(PH, PW), dtype=np.int64)
# 2x2 stride-2 max over raster-order input: blocks are contiguous groups of
# four pixels (two rows of two), so reshape is (PH/2*PW/2, 2, 2).
pout = pin.reshape(-1, 4).max(axis=1)
write_mem("pool_input.mem", [w8(v) for v in pin.reshape(-1)])
write_mem("pool_golden.mem", [w8(v) for v in pout.reshape(-1)])

# ----------------------------------------------------------------- tb_fc ---
print("tb_fc")
NI, NO = 64, 16
fx = rng.integers(-127, 128, size=NI, dtype=np.int64)
fw = rng.integers(-128, 128, size=(NO, NI), dtype=np.int64)   # 8-bit signed
fb = rng.integers(-(2**20), 2**20, size=NO, dtype=np.int64)
facc = (fb + fw @ fx).astype(np.int32)
write_mem("fc_input.mem", [w8(v) for v in fx])
write_mem("fc_weights.mem", [w8(v) for v in fw.reshape(-1)])
write_mem("fc_bias.mem", [w32(v) for v in fb])
write_mem("fc_golden.mem", [w32(v) for v in facc])

# ---------------------------------------------------------------- tb_e2e ---
print("tb_e2e scaled pipeline")
E_CI, E_H, E_W = 3, 32, 32
e_in = rng.integers(-127, 128, size=(E_CI, E_H, E_W), dtype=np.int64)


def conv_gold(x, wt, bias, relu, mult, shift):
    """x: (CI,H,W) int; wt: (CO,CI,3,3); returns int8 (CO,H,W)."""
    CO_, CI_, _, _ = wt.shape
    Hh, Ww = x.shape[1], x.shape[2]
    xp = np.pad(x, ((0, 0), (1, 1), (1, 1)))
    a = np.repeat(bias[:, None, None], Hh * Ww, axis=1).reshape(CO_, Hh, Ww)
    for o in range(CO_):
        for ci in range(CI_):
            for kh in range(3):
                for kw in range(3):
                    a[o] += wt[o, ci, kh, kw] * xp[ci, kh:kh + Hh, kw:kw + Ww]
    out = np.empty_like(a, dtype=np.int64)
    for o in range(CO_):
        for y in range(Hh):
            for xx in range(Ww):
                out[o, y, xx] = requant(a[o, y, xx], mult, shift, relu)
    return out.astype(np.int8)


def rand_w4(shape):
    return rng.integers(-8, 8, size=shape, dtype=np.int64)


def rand_w8(shape):
    return rng.integers(-128, 128, size=shape, dtype=np.int64)


# layer configs: (name, op, ci, co, h, w, relu, mult, shift)
L = []
w0 = rand_w4((8, 3, 3, 3)); b0 = rng.integers(-500, 501, 8)
L.append(("conv0", 0, 3, 8, 32, 32, 1, 3, 2, w0, b0))
w1 = rand_w4((8, 8, 3, 3)); b1e = rng.integers(-500, 501, 8)
L.append(("conv1", 0, 8, 8, 32, 32, 1, 5, 3, w1, b1e))
L.append(("pool0", 1, 8, 8, 32, 32, 0, 0, 0, None, None))
w3 = rand_w4((16, 8, 3, 3)); b3 = rng.integers(-500, 501, 16)
L.append(("conv3", 0, 8, 16, 16, 16, 1, 7, 3, w3, b3))
L.append(("pool1", 1, 16, 16, 16, 16, 0, 0, 0, None, None))
w5 = rand_w8((32, 1024)); b5 = rng.integers(-(2**20), 2**20, 32)
L.append(("fc5", 2, 1024, 32, 0, 0, 1, 11, 4, w5, b5))
w6 = rand_w8((10, 32)); b6 = rng.integers(-(2**20), 2**20, 10)
L.append(("fc6", 2, 32, 10, 0, 0, 0, 0, 0, w6, b6))  # bypass: acc[7:0]

cur = e_in
for name, op, ci, co, h, w, relu, mult, shift, wt, bias in L:
    if op == 0:
        cur = conv_gold(cur, wt, bias, relu, mult, shift)
        write_mem(f"e2e_{name}_weights.mem", [w4(v) for v in wt.reshape(-1)])
        write_mem(f"e2e_{name}_bias.mem", [w32(v) for v in bias])
    elif op == 1:
        C, Hh, Ww = cur.shape
        cur = cur.reshape(C, Hh // 2, 2, Ww // 2, 2).max(axis=(2, 4)).astype(np.int8)
    else:
        flat = cur.reshape(-1).astype(np.int64)
        assert flat.size == ci, (name, flat.size, ci)
        accs = (bias + wt @ flat).astype(np.int32)
        if relu or shift or mult:
            cur = np.array([requant(a, mult, shift, relu) for a in accs],
                           dtype=np.int8)
        else:
            cur = (accs & 0xFF).astype(np.int64)  # bypass: acc[7:0]
        write_mem(f"e2e_{name}_weights.mem", [w8(v) for v in wt.reshape(-1)])
        write_mem(f"e2e_{name}_bias.mem", [w32(v) for v in bias])
    write_mem(f"e2e_dbg_{name}.mem", [w8(v) for v in np.asarray(cur).reshape(-1)])

write_mem("e2e_input.mem", [w8(v) for v in e_in.reshape(-1)])
write_mem("e2e_golden.mem", [w8(v) for v in np.asarray(cur).reshape(-1)])
print("e2e final:", np.asarray(cur).reshape(-1).tolist())
print("ALL GOLDEN FILES GENERATED")
