import 'dart:io';

import 'package:flutter_scene/src/material/brdf_lut_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the shipped BRDF LUT asset matches the CPU builder byte for byte', () {
    // Regenerate with `dart run tool/generate_brdf_lut.dart`.
    final shipped = File(brdfLutAssetPath).readAsBytesSync();
    final built = computeBrdfLutBytes();

    expect(shipped.length, brdfLutSize * brdfLutSize * 4 * 2);
    expect(shipped, orderedEquals(built));
  });

  test('the asset is declared in the pubspec under its load key', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- $brdfLutAssetPath'));
    expect(brdfLutAssetKey, 'packages/flutter_scene/$brdfLutAssetPath');
  });

  test('texels hold (scale, bias, 0, 1) as little-endian half floats', () {
    final bytes = computeBrdfLutBytes(size: 2, sampleCount: 16);
    expect(bytes.length, 2 * 2 * 4 * 2);
    for (var texel = 0; texel < 4; texel++) {
      final o = texel * 8;
      expect(bytes[o + 4] | bytes[o + 5] << 8, 0); // half 0.0
      expect(bytes[o + 6] | bytes[o + 7] << 8, 0x3C00); // half 1.0
    }
  });
}
