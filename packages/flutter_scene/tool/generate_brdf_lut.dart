// Bakes the BRDF lookup table the runtime loads instead of computing it.
// Run from the package root: dart run tool/generate_brdf_lut.dart
import 'dart:io';

import 'package:flutter_scene/src/material/brdf_lut_data.dart';

void main() {
  final bytes = computeBrdfLutBytes();
  File(brdfLutAssetPath).writeAsBytesSync(bytes);
  stdout.writeln('Wrote ${bytes.length} bytes to $brdfLutAssetPath');
}
