#!/usr/bin/env python3
import sys
from pathlib import Path
import numpy as np


def encode_dense_to_tssc(weights: np.ndarray):
    """기존 quantized_parameters.npz의 가중치에 논문 Algorithm 1(4b + 8:16 PQP + VBSS + CBBLS) 적용"""
    w = weights.astype(np.float32)
    if np.issubdtype(weights.dtype, np.integer):
        scale = max(1.0, float(np.max(np.abs(w))))
        codes = np.clip(np.round(w / scale * 7.0), -7, 7).astype(np.int8)
    else:
        y = np.tanh(w)
        scale = max(1e-8, float(np.max(np.abs(y))))
        codes = np.clip(np.round(y / scale * 7.0), -7, 7).astype(np.int8)

    # 입력 채널(In_C) 축을 마지막으로 이동 후 16개씩 그룹화 (논문 Section III-A)
    by_channel = np.moveaxis(codes, 1, -1).copy(order="C")
    channels = by_channel.shape[-1]
    groups = by_channel.reshape(-1, 16)

    # Stage 1: 8:16 PQP (0이 8개 미만인 그룹은 절댓값이 작은 원소를 0으로 프루닝)
    zeros = (groups == 0).sum(axis=1)
    for idx in np.where(zeros < 8)[0]:
        row = groups[idx]
        weakest = np.argsort(np.abs(row), kind="stable")[:8]
        row[weakest] = 0
        groups[idx] = row

    # Stage 1: VBSS (그룹당 앞쪽 8개의 0을 제거하고 16-bit VLI 생성)
    zero_mask = groups == 0
    eliminated = zero_mask & (zero_mask.cumsum(axis=1) <= 8)
    kept_mask = ~eliminated
    kept_codes = groups[kept_mask].reshape(-1, 8).astype(np.int8)
    vli = (kept_mask.astype(np.uint16) * (1 << np.arange(16, dtype=np.uint16))).sum(axis=1).astype(np.uint16)

    # Stage 2: CBBLS (SMR 변환 후 0이 아닌 열만 4-bit BLI 및 평면 우선 bitplanes로 패킹)
    sign_mag = np.abs(kept_codes).astype(np.uint8) | ((kept_codes < 0).astype(np.uint8) << 3)
    bli = np.bitwise_or.reduce(sign_mag, axis=1).astype(np.uint8)

    bit_pos_8 = 1 << np.arange(8, dtype=np.uint8)
    planes = []
    for bit_idx in range(4):  # 0:M0, 1:M1, 2:M2, 3:Sign
        active = (bli & (1 << bit_idx)) != 0
        if np.any(active):
            bits = ((sign_mag[active] >> bit_idx) & 1).astype(np.uint8)
            planes.append((bits * bit_pos_8).sum(axis=1).astype(np.uint8))

    bitplanes = np.concatenate(planes, axis=0) if planes else np.empty((0,), dtype=np.uint8)
    pruned_codes = np.moveaxis(groups.reshape(by_channel.shape), -1, 1)
    return pruned_codes, vli, bli, bitplanes


def export_tssc_test(npz_path: str, out_dir: str = "./tssc_sim", num_groups: int = 36):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    npz = np.load(npz_path)

    # best_w4_kd.npz 포맷과 기존 quantized_parameters.npz 포맷 모두 자동 인식
    if "features_2_vli" in npz:
        codes = npz["features_2_codes"]
        vli = npz["features_2_vli"]
        bli = npz["features_2_bli"]
        bitplanes = npz["features_2_bitplanes"]
        src_label = "features_2 (best_w4_kd.npz)"
    elif "conv2_weights" in npz:
        codes, vli, bli, bitplanes = encode_dense_to_tssc(npz["conv2_weights"])
        src_label = "conv2_weights (quantized_parameters.npz -> TSSC encoded)"
    else:
        raise KeyError(f"지원하는 Conv2 키가 없습니다. 포함된 키: {list(npz.keys())}")

    cnt_m0 = int(np.count_nonzero((bli & 1) != 0))
    cnt_m1 = int(np.count_nonzero((bli & 2) != 0))
    cnt_m2 = int(np.count_nonzero((bli & 4) != 0))
    cnt_sg = int(np.count_nonzero((bli & 8) != 0))
    assert cnt_m0 + cnt_m1 + cnt_m2 + cnt_sg == len(bitplanes)

    # 출력 채널 1개분(3x3x64 = 576 weights = 36 groups) 추출
    by_ch = np.moveaxis(codes, 1, -1).reshape(-1, 16)[:num_groups]
    vli_sub = vli[:num_groups]
    bli_sub = bli[:num_groups]

    # 테스트용 4-bit 무부호 입력 활성화(0~15) 생성 및 소프트웨어 정답(Golden Psum) 계산
    rng = np.random.default_rng(2026)
    act_sub = rng.integers(0, 16, size=(num_groups, 16), dtype=np.uint8)
    golden_psum = int(np.sum(act_sub.astype(np.int64) * by_ch.astype(np.int64)))

    # Verilog $readmemb / $readmemh 용 .mem 저장
    (out / "tssc_vli.mem").write_text("\n".join(f"{int(x):016b}" for x in vli_sub) + "\n")
    (out / "tssc_bli.mem").write_text("\n".join(f"{int(x):04b}" for x in bli_sub) + "\n")
    (out / "tssc_bp.mem").write_text("\n".join(f"{int(x):02x}" for x in bitplanes) + "\n")

    act_lines = []
    for grp in act_sub:
        word64 = 0
        for idx, val in enumerate(grp):
            word64 |= (int(val) & 0xF) << (4 * idx)
        act_lines.append(f"{word64:016x}")
    (out / "tssc_act.mem").write_text("\n".join(act_lines) + "\n")

    meta_lines = [
        f"{golden_psum & 0xFFFFFFFF:08x}",
        f"{0:08x}",
        f"{cnt_m0:08x}",
        f"{cnt_m0 + cnt_m1:08x}",
        f"{cnt_m0 + cnt_m1 + cnt_m2:08x}",
    ]
    (out / "tssc_golden.mem").write_text("\n".join(meta_lines) + "\n")
    print(f"Source: {src_label}")
    print(f"Exported {num_groups} groups to {out}/ | Golden psum = {golden_psum}")


if __name__ == "__main__":
    target_npz = sys.argv[1] if len(sys.argv) > 1 else "../20261207T122732547426Z/quantized_parameters.npz"
    export_tssc_test(target_npz)
