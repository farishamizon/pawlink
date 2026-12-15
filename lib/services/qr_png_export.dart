import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:qr_flutter/qr_flutter.dart';

Future<Uint8List> renderQrPng(String payload) async {
  const targetSize = 1200;
  const quietZoneModules = 4;
  final qr = QrImage(
    QrCode.fromData(data: payload, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  final totalModules = qr.moduleCount + 2 * quietZoneModules;
  final modulePixels = (targetSize / totalModules).round();
  final size = totalModules * modulePixels;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final paint = ui.Paint()..isAntiAlias = false;
  canvas.drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src);
  paint.color = const ui.Color(0xFF000000);
  for (var row = 0; row < qr.moduleCount; row++) {
    for (var column = 0; column < qr.moduleCount; column++) {
      if (qr.isDark(row, column)) {
        canvas.drawRect(
          ui.Rect.fromLTWH(
            ((column + quietZoneModules) * modulePixels).toDouble(),
            ((row + quietZoneModules) * modulePixels).toDouble(),
            modulePixels.toDouble(),
            modulePixels.toDouble(),
          ),
          paint,
        );
      }
    }
  }

  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(size, size);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('Unable to encode the QR image.');
      return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
