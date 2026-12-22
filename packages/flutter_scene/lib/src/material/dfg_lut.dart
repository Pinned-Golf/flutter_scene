import 'dart:typed_data';

import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:flutter_scene/src/material/brdf_lut_data.dart';

/// Uploads the split-sum "environment BRDF" (DFG) lookup table (see
/// [computeBrdfLutBytes]) as an RGBA16F texture.
///
/// The texture is sampled linearly, clamped, with the standard convention
/// `texture(brdf_lut, vec2(n·v, roughness))` (V axis is roughness, 0 at the
/// smooth end). Half-float linear filtering is core in GLES 3.0 / WebGL2.
gpu.Texture createBrdfLutTexture(ByteData bytes, {int size = brdfLutSize}) {
  final texture = gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
    size,
    size,
    format: gpu.PixelFormat.r16g16b16a16Float,
  );
  texture.overwrite(bytes);
  return texture;
}
