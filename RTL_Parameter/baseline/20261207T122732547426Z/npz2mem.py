#!/bin/python3
"""
 * @file npz2mem.py
 * =====
 * Convert .npz file to .mem
 *
 * ZepN <zepn.git@gmail.com> +2026.12.09
"""


import json
import sys
from pathlib import Path
import numpy as np


def float_to_fixed_int(arr: np.ndarray, total_bits: int = 32, frac_bits: int = 16) -> np.ndarray:
    scaled = np.round(arr.astype(np.float64) * (1 << frac_bits))
    min_val = -(1 << (total_bits - 1))
    max_val = (1 << (total_bits - 1)) - 1
    return np.clip(scaled, min_val, max_val).astype(np.int64)


def write_mem(filepath: Path, flat_int_arr: np.ndarray, bit_width: int, fmt: str = "hex") -> int:
    flat = flat_int_arr.reshape(-1)
    if flat.size == 0:
        return 0
    mask = (1 << bit_width) - 1
    if fmt == "bin":
        lines = [format(int(v) & mask, f"0{bit_width}b") for v in flat]
    elif fmt == "hex":
        hex_digits = (bit_width + 3) // 4
        lines = [format(int(v) & mask, f"0{hex_digits}x") for v in flat]
    else:
        raise ValueError("fmt must be 'bin' or 'hex'")
    filepath.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return int(flat.size)


def verify_mem(filepath: Path, expected_int_arr: np.ndarray, bit_width: int, fmt: str = "hex") -> None:
    flat = expected_int_arr.reshape(-1)
    if flat.size == 0:
        return
    base = 2 if fmt == "bin" else 16
    mask = (1 << bit_width) - 1
    lines = filepath.read_text(encoding="utf-8").strip().splitlines()
    if len(lines) != flat.size:
        raise AssertionError(f"{filepath.name}: line count {len(lines)} != {flat.size}")
    parsed = np.array([int(line, base) for line in lines], dtype=np.uint64)
    expected_masked = np.array([int(v) & mask for v in flat], dtype=np.uint64)
    if not np.array_equal(parsed, expected_masked):
        raise AssertionError(f"{filepath.name}: bit-true mismatch detected")


def infer_spec(key: str, arr: np.ndarray, fixed_total_bits: int, fixed_frac_bits: int, int_weight_bits: int | None):
    # 1. 논문 TSSC 압축 전용 키
    if key.endswith("_vli"):
        return 16, "bin", arr
    if key.endswith("_bli"):
        return 4, "bin", arr
    if key.endswith("_bitplanes"):
        return 8, "hex", arr
    if key.endswith("_codes") or key.endswith("_kept_codes"):
        return 4, "hex", arr

    # 2. 일반 가중치 / 바이어스 / 스케일 키 (단수·복수 모두 지원)
    is_weight = key.endswith(("_weight", "_weights"))
    is_bias_or_scale = key.endswith(("_bias", "_biases", "_scale", "_scales"))

    if is_weight or is_bias_or_scale:
        if np.issubdtype(arr.dtype, np.integer):
            # 이미 양자화된 정수 배열인 경우 스케일링 없이 원본 정수값 유지
            if is_weight and int_weight_bits is not None:
                bit_width = int_weight_bits
            else:
                bit_width = int(arr.dtype.itemsize * 8)
            return bit_width, "hex", arr
        elif np.issubdtype(arr.dtype, np.floating):
            # 부동소수점 배열인 경우 고정소수점(Q format) 정수로 변환
            target_arr = float_to_fixed_int(arr, fixed_total_bits, fixed_frac_bits)
            return fixed_total_bits, "hex", target_arr

    raise KeyError(f"Unknown NPZ key format: {key} (dtype={arr.dtype}, shape={arr.shape})")


def export_npz_to_mem(
    npz_path: str,
    out_dir: str,
    fixed_total_bits: int = 32,
    fixed_frac_bits: int = 16,
    int_weight_bits: int | None = None,
):
    npz_file = Path(npz_path)
    export_root = Path(out_dir)
    export_root.mkdir(parents=True, exist_ok=True)

    meta_file = npz_file.parent / "quantization_metadata.json"
    source_meta = json.loads(meta_file.read_text(encoding="utf-8")) if meta_file.is_file() else None

    manifest = {
        "source_npz": str(npz_file),
        "fixed_point_format_for_float": f"Q{fixed_total_bits - fixed_frac_bits}.{fixed_frac_bits}",
        "source_metadata": source_meta,
        "arrays": {},
    }

    with np.load(npz_file) as data:
        print(f"{'KEY':<28} {'DTYPE':<10} {'SHAPE':<20} {'BITS':<6} {'DEPTH':<10} {'TASK'}")
        print("-" * 88)
        for key in sorted(data.keys()):
            arr = data[key]
            bit_width, fmt, target_arr = infer_spec(
                key, arr, fixed_total_bits, fixed_frac_bits, int_weight_bits
            )
            mem_path = export_root / f"{key}.mem"
            depth = write_mem(mem_path, target_arr, bit_width, fmt)
            verify_mem(mem_path, target_arr, bit_width, fmt)

            task = "$readmemb" if fmt == "bin" else "$readmemh"
            manifest["arrays"][key] = {
                "file": mem_path.name if depth > 0 else None,
                "source_dtype": str(arr.dtype),
                "original_shape": list(arr.shape),
                "depth": depth,
                "bit_width": bit_width,
                "verilog_task": task,
            }
            print(f"{key:<28} {str(arr.dtype):<10} {str(list(arr.shape)):<20} {bit_width:<6} {depth:<10} {task}")

    manifest_path = export_root / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"\nExport & bit-true verification complete: {export_root} ({len(manifest['arrays'])} entries)")


if __name__ == "__main__":
    target_npz = sys.argv[1] if len(sys.argv) > 1 else "./quantized_parameters.npz"
    # int8 가중치를 4비트 폭(1자리 hex)으로 자르려면 int_weight_bits=4 로 변경
    export_npz_to_mem(
        target_npz,
        "./mem_export",
        fixed_total_bits=32,
        fixed_frac_bits=16,
        int_weight_bits=None,
    )
