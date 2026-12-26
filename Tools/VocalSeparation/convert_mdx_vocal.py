#!/usr/bin/env python3
"""Convert UVR MDX-Net vocal separation ONNX weights to Core ML (.mlpackage).

Verifies numerical accuracy (SNR, max error, NaN/Inf) and latency against
FP32 ONNX Runtime ground truth, evaluates FP16 vs INT8 linear weight
quantization, and writes a reference JSON fixture for Swift STFT checks.
"""

from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.request
from pathlib import Path
from typing import Tuple

import coremltools as ct
import numpy as np
import onnx
import onnxruntime as ort
import torch
from onnx2torch import convert as onnx2torch_convert


DEFAULT_MODELS = {
    "kim_vocal_2": {
        "url": "https://github.com/TRvlvr/model_repo/releases/download/all_public_uvr_models/Kim_Vocal_2.onnx",
        "filename": "Kim_Vocal_2.onnx",
        "n_fft": 7680,
        "hop_length": 1024,
        "dim_f": 3072,
        "compensate": 1.009,
        "author": "Kimberley Jensen (Kim_Vocal_2); UVR (Anjok07 / aufr33)",
        "description": "MDX-Net vocal separation model (Kim_Vocal_2) for MeloX Karaoke mode.",
    },
    "voc_ft": {
        "url": "https://github.com/TRvlvr/model_repo/releases/download/all_public_uvr_models/UVR-MDX-NET-Voc_FT.onnx",
        "filename": "UVR-MDX-NET-Voc_FT.onnx",
        "n_fft": 7680,
        "hop_length": 1024,
        "dim_f": 3072,
        "compensate": 1.021,
        "author": "Ultimate Vocal Remover (Anjok07 / aufr33)",
        "description": "MDX-Net vocal separation model (UVR-MDX-NET-Voc_FT) for MeloX Karaoke mode.",
    },
}


def download_if_needed(url: str, dest: Path) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists() and dest.stat().st_size > 1_000_000:
        print(f"Using cached ONNX: {dest} ({dest.stat().st_size / 1e6:.1f} MB)")
        return dest
    print(f"Downloading {url} -> {dest} ...")
    tmp = dest.with_suffix(".onnx.part")
    urllib.request.urlretrieve(url, tmp)
    tmp.replace(dest)
    print(f"Downloaded {dest} ({dest.stat().st_size / 1e6:.1f} MB)")
    return dest


def inspect_onnx(onnx_path: Path) -> Tuple[str, str, list, list]:
    model = onnx.load(str(onnx_path))
    inp = model.graph.input[0]
    out = model.graph.output[0]

    def shape_of(value_info):
        dims = []
        for d in value_info.type.tensor_type.shape.dim:
            if d.dim_value > 0:
                dims.append(d.dim_value)
            elif d.dim_param:
                dims.append(d.dim_param)
            else:
                dims.append("?")
        return dims

    in_shape = shape_of(inp)
    out_shape = shape_of(out)
    print(f"ONNX input:  {inp.name} shape={in_shape}")
    print(f"ONNX output: {out.name} shape={out_shape}")
    return inp.name, out.name, in_shape, out_shape


def fix_onnx_dim(onnx_path: Path, fixed_path: Path, batch: int, dim_f: int, dim_t: int) -> Path:
    model = onnx.load(str(onnx_path))
    inp = model.graph.input[0]
    shape = inp.type.tensor_type.shape
    target = [batch, 4, dim_f, dim_t]
    for i, val in enumerate(target):
        if i < len(shape.dim):
            shape.dim[i].ClearField("dim_param")
            shape.dim[i].dim_value = val

    out = model.graph.output[0]
    out_shape = out.type.tensor_type.shape
    for i, val in enumerate(target):
        if i < len(out_shape.dim):
            out_shape.dim[i].ClearField("dim_param")
            out_shape.dim[i].dim_value = val

    # Clear inferred value_info so shape inference recomputes with fixed dims
    while len(model.graph.value_info) > 0:
        model.graph.value_info.pop()
    try:
        model = onnx.shape_inference.infer_shapes(model)
    except Exception as exc:
        print(f"Warning: onnx.shape_inference failed (continuing): {exc}")

    onnx.save(model, str(fixed_path))
    return fixed_path


def make_test_audio(dim_t: int, hop_length: int, sample_rate: int = 44100) -> Tuple[np.ndarray, np.ndarray]:
    chunk_samples = (dim_t - 1) * hop_length
    t = np.arange(chunk_samples, dtype=np.float32) / float(sample_rate)
    # Realistic vocal-band harmonics + bass + slight stereo spread + gentle noise
    rng = np.random.default_rng(42)
    vocal = (
        0.25 * np.sin(2.0 * np.pi * 440.0 * t)
        + 0.16 * np.sin(2.0 * np.pi * 880.0 * t + 0.3)
        + 0.10 * np.sin(2.0 * np.pi * 1320.0 * t + 0.7)
        + 0.06 * np.sin(2.0 * np.pi * 2200.0 * t)
    )
    # Vibrato/envelope modulation
    vocal *= (0.65 + 0.35 * np.sin(2.0 * np.pi * 5.0 * t))
    bass = 0.25 * np.sin(2.0 * np.pi * 82.41 * t)
    pad_l = 0.12 * np.sin(2.0 * np.pi * 329.63 * t)
    pad_r = 0.12 * np.sin(2.0 * np.pi * 329.63 * t + 0.9)
    noise_l = 0.02 * rng.standard_normal(chunk_samples).astype(np.float32)
    noise_r = 0.02 * rng.standard_normal(chunk_samples).astype(np.float32)

    left = (vocal + bass + pad_l + noise_l).astype(np.float32)
    right = (vocal * 0.98 + bass + pad_r + noise_r).astype(np.float32)

    peak = max(float(np.max(np.abs(left))), float(np.max(np.abs(right))), 1e-6)
    scale = 0.8 / peak
    return left * scale, right * scale


def compute_stft_tensor(
    left: np.ndarray,
    right: np.ndarray,
    n_fft: int,
    hop_length: int,
    dim_f: int,
) -> np.ndarray:
    window = torch.hann_window(n_fft, periodic=True, dtype=torch.float32)
    stereo = torch.from_numpy(np.stack([left, right], axis=0))  # [2, N]
    spec = torch.stft(
        stereo,
        n_fft=n_fft,
        hop_length=hop_length,
        win_length=n_fft,
        window=window,
        center=True,
        pad_mode="reflect",
        normalized=False,
        return_complex=True,
    )  # [2, n_fft//2+1, dim_t]
    spec = spec[:, :dim_f, :]
    l_re = spec[0].real
    l_im = spec[0].imag
    r_re = spec[1].real
    r_im = spec[1].imag
    tensor = torch.stack([l_re, l_im, r_re, r_im], dim=0).unsqueeze(0).contiguous()
    return tensor.numpy().astype(np.float32)


def metrics(ref: np.ndarray, cand: np.ndarray) -> dict:
    has_nan_inf = bool(not np.all(np.isfinite(cand)))
    if has_nan_inf:
        return {"has_nan_inf": True, "snr_db": float("-inf"), "max_abs_err": float("inf"), "rms_err": float("inf")}
    diff = ref.astype(np.float64) - cand.astype(np.float64)
    signal_power = float(np.sum(ref.astype(np.float64) ** 2))
    noise_power = float(np.sum(diff ** 2))
    if noise_power <= 1e-30:
        snr = 120.0
    else:
        snr = 10.0 * np.log10(max(signal_power, 1e-30) / noise_power)
    return {
        "has_nan_inf": False,
        "snr_db": float(snr),
        "max_abs_err": float(np.max(np.abs(diff))),
        "rms_err": float(np.sqrt(np.mean(diff ** 2))),
    }


def bench_coreml(mlmodel: ct.models.MLModel, spec_np: np.ndarray, warmup: int = 1, runs: int = 3) -> Tuple[np.ndarray, float]:
    out = None
    for _ in range(warmup):
        out = mlmodel.predict({"spectrogram": spec_np})["vocal_spectrogram"]
    times = []
    for _ in range(runs):
        t0 = time.perf_counter()
        out = mlmodel.predict({"spectrogram": spec_np})["vocal_spectrogram"]
        times.append((time.perf_counter() - t0) * 1000.0)
    return np.asarray(out, dtype=np.float32), float(np.median(times))


def directory_size_mb(path: Path) -> float:
    total = sum(f.stat().st_size for f in path.rglob("*") if f.is_file())
    return total / (1024.0 * 1024.0)


def try_dim_t(onnx_path: Path, dim_f: int, dim_t: int, n_fft: int, hop_length: int, work_dir: Path):
    print(f"\n--- Testing dim_t={dim_t} (chunk={(dim_t - 1) * hop_length / 44100:.2f}s) ---")
    fixed_path = work_dir / f"{onnx_path.stem}_t{dim_t}.onnx"
    try:
        fix_onnx_dim(onnx_path, fixed_path, batch=1, dim_f=dim_f, dim_t=dim_t)
        left, right = make_test_audio(dim_t=dim_t, hop_length=hop_length)
        spec_np = compute_stft_tensor(left, right, n_fft=n_fft, hop_length=hop_length, dim_f=dim_f)
        print(f"STFT tensor shape: {spec_np.shape}, range=[{spec_np.min():.2f}, {spec_np.max():.2f}]")

        sess = ort.InferenceSession(str(fixed_path), providers=["CPUExecutionProvider"])
        ort_in = sess.get_inputs()[0].name
        t0 = time.perf_counter()
        ort_out = sess.run(None, {ort_in: spec_np})[0].astype(np.float32)
        ort_ms = (time.perf_counter() - t0) * 1000.0
        print(f"ORT FP32 ok: out={ort_out.shape}, range=[{ort_out.min():.2f}, {ort_out.max():.2f}], time={ort_ms:.1f}ms")

        torch_model = onnx2torch_convert(str(fixed_path))
        torch_model.eval()
        with torch.no_grad():
            pt_out = torch_model(torch.from_numpy(spec_np)).numpy().astype(np.float32)
        pt_m = metrics(ort_out, pt_out)
        print(f"onnx2torch vs ORT: SNR={pt_m['snr_db']:.2f} dB, max_err={pt_m['max_abs_err']:.5f}, nan_inf={pt_m['has_nan_inf']}")
        if pt_m["has_nan_inf"] or pt_m["snr_db"] < 40.0:
            raise RuntimeError(f"onnx2torch numerical mismatch: {pt_m}")

        example = torch.from_numpy(spec_np)
        with torch.no_grad():
            traced = torch.jit.trace(torch_model, example)

        return traced, left, right, spec_np, ort_out
    except Exception as exc:
        print(f"dim_t={dim_t} failed: {exc}")
        return None


def convert_model(
    traced,
    spec_np: np.ndarray,
    ort_out: np.ndarray,
    dim_f: int,
    dim_t: int,
    precision,
    label: str,
    save_path: Path,
    meta: dict,
):
    print(f"\nConverting CoreML ({label})...")
    mlmodel = ct.convert(
        traced,
        convert_to="mlprogram",
        inputs=[ct.TensorType(name="spectrogram", shape=(1, 4, dim_f, dim_t), dtype=np.float32)],
        outputs=[ct.TensorType(name="vocal_spectrogram", dtype=np.float32)],
        compute_precision=precision,
        minimum_deployment_target=ct.target.macOS15,
    )
    mlmodel.author = meta["author"]
    mlmodel.short_description = meta["description"]
    mlmodel.input_description["spectrogram"] = (
        f"1 x 4 x {dim_f} x {dim_t} stereo complex STFT [L_re, L_im, R_re, R_im] "
        f"(n_fft={meta['n_fft']}, hop={meta['hop_length']}, reflect-padded periodic Hann)."
    )
    mlmodel.output_description["vocal_spectrogram"] = (
        f"1 x 4 x {dim_f} x {dim_t} estimated vocal complex STFT."
    )

    if save_path.exists():
        import shutil
        shutil.rmtree(save_path)
    save_path.parent.mkdir(parents=True, exist_ok=True)
    mlmodel.save(str(save_path))
    size_mb = directory_size_mb(save_path)

    # Reload to measure actual runtime behavior matching Xcode-compiled model
    reloaded = ct.models.MLModel(str(save_path), compute_units=ct.ComputeUnit.ALL)
    coreml_out, ms = bench_coreml(reloaded, spec_np)
    m = metrics(ort_out, coreml_out)
    print(
        f"CoreML {label}: size={size_mb:.2f} MB, time={ms:.1f} ms, "
        f"SNR={m['snr_db']:.2f} dB, max_err={m['max_abs_err']:.5f}, nan_inf={m['has_nan_inf']}"
    )
    return mlmodel, coreml_out, m, ms, size_mb


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", choices=list(DEFAULT_MODELS.keys()), default="kim_vocal_2")
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/melox-mdx"))
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("/Users/gouzuang/Code/MeloX/MeloXShared/Karaoke/Models/MDXVocalSeparator.mlpackage"),
    )
    parser.add_argument(
        "--reference-json",
        type=Path,
        default=Path("/tmp/melox-mdx/reference_test.json"),
    )
    parser.add_argument(
        "--dim-t",
        type=int,
        nargs="+",
        default=[128, 256],
        help="Candidate dim_t values to try in order",
    )
    args = parser.parse_args()

    meta = DEFAULT_MODELS[args.model]
    onnx_path = download_if_needed(meta["url"], args.work_dir / meta["filename"])
    inspect_onnx(onnx_path)

    chosen = None
    chosen_dim_t = None
    for dim_t in args.dim_t:
        res = try_dim_t(
            onnx_path=onnx_path,
            dim_f=meta["dim_f"],
            dim_t=dim_t,
            n_fft=meta["n_fft"],
            hop_length=meta["hop_length"],
            work_dir=args.work_dir,
        )
        if res is not None:
            chosen = res
            chosen_dim_t = dim_t
            break

    if chosen is None or chosen_dim_t is None:
        print("ERROR: Failed to convert ONNX model for all candidate dim_t values.")
        return 1

    traced, left, right, spec_np, ort_out = chosen
    fp16_path = args.work_dir / "candidate_fp16.mlpackage"
    int8_path = args.work_dir / "candidate_int8.mlpackage"
    fp32_path = args.work_dir / "candidate_fp32.mlpackage"

    mlmodel_fp16, out_fp16, m_fp16, ms_fp16, size_fp16 = convert_model(
        traced,
        spec_np,
        ort_out,
        dim_f=meta["dim_f"],
        dim_t=chosen_dim_t,
        precision=ct.precision.FLOAT16,
        label="FP16",
        save_path=fp16_path,
        meta=meta,
    )

    final_path = None
    final_out = None
    final_label = None
    final_metrics = None
    final_ms = None
    final_size = None

    if not m_fp16["has_nan_inf"] and m_fp16["snr_db"] >= 30.0:
        final_path = fp16_path
        final_out = out_fp16
        final_label = "FP16"
        final_metrics = m_fp16
        final_ms = ms_fp16
        final_size = size_fp16

        # Try INT8 symmetric linear weight quantization
        print("\nTesting INT8 symmetric linear weight quantization...")
        try:
            op_config = ct.optimize.coreml.OpLinearQuantizerConfig(
                mode="linear_symmetric",
                weight_threshold=512,
            )
            config = ct.optimize.coreml.OptimizationConfig(global_config=op_config)
            mlmodel_int8 = ct.optimize.coreml.linear_quantize_weights(mlmodel_fp16, config=config)
            import shutil
            if int8_path.exists():
                shutil.rmtree(int8_path)
            mlmodel_int8.save(str(int8_path))
            size_int8 = directory_size_mb(int8_path)
            reloaded_int8 = ct.models.MLModel(str(int8_path), compute_units=ct.ComputeUnit.ALL)
            out_int8, ms_int8 = bench_coreml(reloaded_int8, spec_np)
            m_int8 = metrics(ort_out, out_int8)
            print(
                f"CoreML INT8: size={size_int8:.2f} MB, time={ms_int8:.1f} ms, "
                f"SNR={m_int8['snr_db']:.2f} dB, max_err={m_int8['max_abs_err']:.5f}, nan_inf={m_int8['has_nan_inf']}"
            )
            if not m_int8["has_nan_inf"] and m_int8["snr_db"] >= 28.0:
                final_path = int8_path
                final_out = out_int8
                final_label = "INT8-weights (FP16 compute)"
                final_metrics = m_int8
                final_ms = ms_int8
                final_size = size_int8
        except Exception as exc:
            print(f"INT8 quantization skipped/failed: {exc}")
    elif m_fp16["has_nan_inf"] or m_fp16["snr_db"] < 20.0:
        print("\nFP16 degraded (< 20 dB or NaN/Inf); retrying with FP32...")
        mlmodel_fp32, out_fp32, m_fp32, ms_fp32, size_fp32 = convert_model(
            traced,
            spec_np,
            ort_out,
            dim_f=meta["dim_f"],
            dim_t=chosen_dim_t,
            precision=ct.precision.FLOAT32,
            label="FP32",
            save_path=fp32_path,
            meta=meta,
        )
        final_path = fp32_path
        final_out = out_fp32
        final_label = "FP32"
        final_metrics = m_fp32
        final_ms = ms_fp32
        final_size = size_fp32
    else:
        # 20 <= SNR < 30: compare against FP32 just in case
        print("\nFP16 SNR in [20, 30) dB; keeping FP16 for now.")
        final_path = fp16_path
        final_out = out_fp16
        final_label = "FP16"
        final_metrics = m_fp16
        final_ms = ms_fp16
        final_size = size_fp16

    import shutil
    if args.output.exists():
        shutil.rmtree(args.output)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    shutil.copytree(final_path, args.output)

    chunk_duration_s = ((chosen_dim_t - 1) * meta["hop_length"]) / 44100.0
    print("\n=== SUMMARY ===")
    print(f"Model:          {args.model} ({meta['filename']})")
    print(f"Precision:      {final_label}")
    print(f"Output path:    {args.output}")
    print(f"Size:           {final_size:.2f} MB")
    print(f"Shape:          [1, 4, {meta['dim_f']}, {chosen_dim_t}] (chunk={chunk_duration_s:.3f}s)")
    print(f"SNR vs ORT:     {final_metrics['snr_db']:.2f} dB")
    print(f"Max abs error:  {final_metrics['max_abs_err']:.5f}")
    print(f"Latency:        {final_ms:.1f} ms ({final_ms / (chunk_duration_s * 1000.0) * 100:.1f}% of chunk)")

    # Dump reference verification fixture for Swift STFT + CoreML checks
    args.reference_json.parent.mkdir(parents=True, exist_ok=True)
    ref_data = {
        "model": args.model,
        "precision": final_label,
        "sampleRate": 44100,
        "nFFT": meta["n_fft"],
        "hopLength": meta["hop_length"],
        "dimF": meta["dim_f"],
        "dimT": chosen_dim_t,
        "compensate": meta["compensate"],
        "chunkSamples": int((chosen_dim_t - 1) * meta["hop_length"]),
        "snrDB": final_metrics["snr_db"],
        "latencyMS": final_ms,
        "sizeMB": final_size,
        # Full deterministic input waveform regenerated in Swift via same formula,
        # plus direct slices for exact STFT & CoreML verification.
        "leftSlice": left[:4096].tolist(),
        "rightSlice": right[:4096].tolist(),
        "stftCheckPoints": [
            {
                "channel": int(c),
                "freq": int(f),
                "frame": int(t),
                "value": float(spec_np[0, c, f, t]),
            }
            for c in [0, 1, 2, 3]
            for f in [0, 1, 16, 77, 150, 512, 1024, 2048, 3071]
            for t in [0, 1, 10, chosen_dim_t // 2, chosen_dim_t - 1]
        ],
        "coremlCheckPoints": [
            {
                "channel": int(c),
                "freq": int(f),
                "frame": int(t),
                "value": float(final_out[0, c, f, t]),
            }
            for c in [0, 1, 2, 3]
            for f in [16, 77, 150, 512, 1024]
            for t in [0, chosen_dim_t // 2, chosen_dim_t - 1]
        ],
    }
    args.reference_json.write_text(json.dumps(ref_data))
    print(f"Wrote reference fixture: {args.reference_json}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
