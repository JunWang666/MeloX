# MDX-Net Vocal Separator (`Kim_Vocal_2`)

This directory contains the Core ML conversion of the `Kim_Vocal_2` MDX-Net vocal
separation model (`MDXVocalSeparator.mlpackage`) used for MeloX's on-device Karaoke
("Sing") mode.

- **Original Model**: `Kim_Vocal_2.onnx` created by Kimberley Jensen (`KimberleyJSN`).
- **Ecosystem**: Ultimate Vocal Remover (`Anjok07` / `aufr33`).
- **Source**: `https://github.com/TRvlvr/model_repo/releases/tag/all_public_uvr_models`
- **Conversion**: FP16 Core ML `mlprogram` (`[1, 4, 3072, 128]`, 31.94 MB, 43.74 dB SNR vs FP32 ONNX Runtime, ~37 ms/chunk on Apple Silicon)
- **Conversion Script**: `Tools/VocalSeparation/convert_mdx_vocal.py`
