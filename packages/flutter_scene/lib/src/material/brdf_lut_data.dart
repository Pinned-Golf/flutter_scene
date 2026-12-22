import 'dart:math' as math;
import 'dart:typed_data';

/// Width and height of the shipped BRDF lookup table.
const int brdfLutSize = 64;

/// The prebaked table, relative to the package root.
const String brdfLutAssetPath = 'assets/brdf_lut.bin';

/// The asset key [brdfLutAssetPath] loads under.
const String brdfLutAssetKey = 'packages/flutter_scene/$brdfLutAssetPath';

/// Computes the split-sum "environment BRDF" (DFG) lookup table: for each
/// `(n·v, roughness)` texel the scale (R) and bias (G) that combine as
/// `F0 * scale + bias` (Karis 2013), as little-endian RGBA16F bytes.
///
/// Too slow to run at load time on low-end devices (seconds on the UI
/// thread), so the runtime loads the copy baked into [brdfLutAssetPath] by
/// `tool/generate_brdf_lut.dart`; a test keeps the two identical.
///
/// Stored as half-float rather than 8-bit: the DFG terms are smooth ramps in
/// `[0, 1]`, and 8 bits visibly bands the specular energy. Row 0 is
/// roughness 0 (smooth); samples sit at texel centers.
Uint8List computeBrdfLutBytes({
  int size = brdfLutSize,
  int sampleCount = 1024,
}) {
  final data = ByteData(size * size * 4 * 2);
  for (var y = 0; y < size; y++) {
    final roughness = (y + 0.5) / size;
    for (var x = 0; x < size; x++) {
      final nDotV = (x + 0.5) / size;
      final ab = _integrateBrdf(nDotV, roughness, sampleCount);
      final o = (y * size + x) * 8;
      data.setUint16(o, _floatToHalf(ab.$1), Endian.little); // scale
      data.setUint16(o + 2, _floatToHalf(ab.$2), Endian.little); // bias
      data.setUint16(o + 4, 0, Endian.little); // half 0.0
      data.setUint16(o + 6, 0x3C00, Endian.little); // half 1.0
    }
  }
  return data.buffer.asUint8List();
}

/// Integrates the split-sum BRDF for a given `nDotV` and perceptual
/// `roughness` (Karis 2013 `IntegrateBRDF`), returning `(scale, bias)`.
(double, double) _integrateBrdf(double nDotV, double roughness, int samples) {
  // View vector in the tangent frame where the normal is +Z.
  final vx = math.sqrt((1.0 - nDotV * nDotV).clamp(0.0, 1.0));
  final vz = nDotV;

  final alpha = roughness * roughness; // GGX importance-sampling width
  final a2m1 = alpha * alpha - 1.0;
  final k = alpha / 2.0; // IBL geometry term k = roughness^2 / 2 (Karis)

  var scale = 0.0;
  var bias = 0.0;
  for (var i = 0; i < samples; i++) {
    final xi1 = i / samples;
    final xi2 = _radicalInverseVdC(i);

    // Importance-sample a GGX half-vector around +Z.
    final phi = 2.0 * math.pi * xi1;
    final cosTheta = math.sqrt(
      ((1.0 - xi2) / (1.0 + a2m1 * xi2)).clamp(0.0, 1.0),
    );
    final sinTheta = math.sqrt((1.0 - cosTheta * cosTheta).clamp(0.0, 1.0));
    // Only H's X and Z matter: the view lies in the X-Z plane (V.y == 0), so
    // the sample's Y component never enters n_dot_l, n_dot_h, or v_dot_h.
    final hx = math.cos(phi) * sinTheta;
    final hz = cosTheta;

    // Reflect the view about the half-vector to get the light direction.
    final vDotH = vx * hx + vz * hz; // V.y is 0
    final lz = 2.0 * vDotH * hz - vz;
    final nDotL = lz;
    if (nDotL <= 0.0) continue;

    final nDotH = hz;
    final vDotHc = vDotH < 0.0 ? 0.0 : vDotH;
    final g = _gSmith(nDotV, nDotL, k);
    final gVis = g * vDotHc / (nDotH * nDotV);
    final fc = _pow5(1.0 - vDotHc);
    scale += (1.0 - fc) * gVis;
    bias += fc * gVis;
  }
  return (scale / samples, bias / samples);
}

double _gSmith(double nDotV, double nDotL, double k) {
  double schlick(double n) => n / (n * (1.0 - k) + k);
  return schlick(nDotV) * schlick(nDotL);
}

double _pow5(double x) {
  final x2 = x * x;
  return x2 * x2 * x;
}

/// Van der Corput radical inverse (base 2), for the Hammersley sequence.
double _radicalInverseVdC(int i) {
  var bits = i & 0xFFFFFFFF;
  bits = ((bits << 16) | (bits >> 16)) & 0xFFFFFFFF;
  bits = (((bits & 0x55555555) << 1) | ((bits & 0xAAAAAAAA) >> 1)) & 0xFFFFFFFF;
  bits = (((bits & 0x33333333) << 2) | ((bits & 0xCCCCCCCC) >> 2)) & 0xFFFFFFFF;
  bits = (((bits & 0x0F0F0F0F) << 4) | ((bits & 0xF0F0F0F0) >> 4)) & 0xFFFFFFFF;
  bits = (((bits & 0x00FF00FF) << 8) | ((bits & 0xFF00FF00) >> 8)) & 0xFFFFFFFF;
  return bits * 2.3283064365386963e-10; // 1 / 2^32
}

final ByteData _f32 = ByteData(4);

/// Encodes a non-negative, well-behaved `double` (the DFG terms are in
/// `[0, 1]`) into an IEEE 754 half-float bit pattern.
int _floatToHalf(double value) {
  _f32.setFloat32(0, value, Endian.little);
  final bits = _f32.getUint32(0, Endian.little);
  final sign = (bits >> 16) & 0x8000;
  final exponent = (bits >> 23) & 0xFF;
  var mantissa = bits & 0x7FFFFF;

  if (exponent == 0xFF) {
    // Inf or NaN.
    return sign | 0x7C00 | (mantissa != 0 ? 0x200 : 0);
  }
  final e = exponent - 127 + 15;
  if (e >= 0x1F) {
    return sign | 0x7C00; // overflow to infinity
  }
  if (e <= 0) {
    if (e < -10) return sign; // underflow to zero
    mantissa |= 0x800000;
    final shift = 14 - e;
    var half = mantissa >> shift;
    if ((mantissa >> (shift - 1)) & 1 != 0) half += 1; // round to nearest
    return sign | half;
  }
  var half = (e << 10) | (mantissa >> 13);
  if ((mantissa & 0x1000) != 0) half += 1; // round to nearest
  return sign | half;
}
