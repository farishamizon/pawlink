import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'finder_photo_limits.dart';
import 'found_pet_photo_draft.dart';

Future<Uint8List> prepareFinderPhoto(Uint8List bytes) async {
  final mime = boundedFinderPhotoType(bytes);
  final source = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mime),
  );
  // The browser applies EXIF orientation by default. Canvas encodes the
  // oriented pixels, without reattaching the source metadata.
  final bitmap = await web.window.createImageBitmap(source).toDart;
  final canvas = web.HTMLCanvasElement();
  try {
    final scale = math.min(
      1.0,
      finderPhotoDimension / math.max(bitmap.width, bitmap.height),
    );
    canvas
      ..width = math.max(1, (bitmap.width * scale).round())
      ..height = math.max(1, (bitmap.height * scale).round());
    final context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    context
      ..fillStyle = '#ffffff'.toJS
      ..fillRect(0, 0, canvas.width, canvas.height)
      ..drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    for (final quality in [0.85, 0.72, 0.58, 0.45]) {
      final result = Completer<web.Blob?>();
      canvas.toBlob(
        ((web.Blob? blob) => result.complete(blob)).toJS,
        'image/jpeg',
        quality.toJS,
      );
      final blob = await result.future;
      if (blob == null || blob.type != 'image/jpeg') break;
      if (blob.size > 0 && blob.size < FoundPetPhotoDraft.maxBytes) {
        return (await blob.arrayBuffer().toDart).toDart.asUint8List();
      }
    }
    throw const FormatException('Unable to compress photo.');
  } finally {
    bitmap.close();
    canvas
      ..width = 0
      ..height = 0;
  }
}
