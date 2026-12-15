import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/services/qr_png_export.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final payload in [
    'http://127.0.0.1:7357/pet/SyntheticPublicId123456789',
    'https://example.test/pet/SyntheticPublicId123456789',
  ]) {
    test('exports a print-ready black-and-white PNG for $payload', () async {
      final png = await renderQrPng(payload);
      expect(png.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);

      final codec = await ui.instantiateImageCodec(png);
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          final qr = QrImage(
            QrCode.fromData(
              data: payload,
              errorCorrectLevel: QrErrorCorrectLevel.M,
            ),
          );
          const quietZoneModules = 4;
          final totalModules = qr.moduleCount + 2 * quietZoneModules;
          expect(image.height, image.width);
          expect(image.width, closeTo(1200, 40));
          expect(image.width % totalModules, 0);

          final modulePixels = image.width ~/ totalModules;
          final rgba = (await image.toByteData())!;
          for (var moduleRow = 0; moduleRow < totalModules; moduleRow++) {
            for (
              var moduleColumn = 0;
              moduleColumn < totalModules;
              moduleColumn++
            ) {
              final qrRow = moduleRow - quietZoneModules;
              final qrColumn = moduleColumn - quietZoneModules;
              final isDark =
                  qrRow >= 0 &&
                  qrRow < qr.moduleCount &&
                  qrColumn >= 0 &&
                  qrColumn < qr.moduleCount &&
                  qr.isDark(qrRow, qrColumn);
              final expected = isDark ? 0x000000FF : 0xFFFFFFFF;
              final xStart = moduleColumn * modulePixels;
              final yStart = moduleRow * modulePixels;
              for (var y = yStart; y < yStart + modulePixels; y++) {
                for (var x = xStart; x < xStart + modulePixels; x++) {
                  if (rgba.getUint32(4 * (y * image.width + x)) != expected) {
                    fail('Unexpected pixel at ($x, $y).');
                  }
                }
              }
            }
          }
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    });
  }
}
