import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/services/finder_photo_limits.dart';

Uint8List jpeg(int width, int height) => Uint8List.fromList([
  0xff, 0xd8,
  0xff, 0xe1, 0, 6, 0x45, 0x78, 0x69, 0x66,
  0xff, 0xc0, 0, 11, 8, height >> 8, height & 255,
  width >> 8, width & 255, 1, 1, 0x11, 0,
  0xff, 0xd9,
]);

void main() {
  test('accepts a camera JPEG with an EXIF marker before dimensions', () {
    expect(boundedFinderPhotoType(jpeg(4608, 3456)), 'image/jpeg');
  });

  test('rejects oversized decoded dimensions and unknown input', () {
    expect(() => boundedFinderPhotoType(jpeg(10000, 10000)), throwsFormatException);
    expect(() => boundedFinderPhotoType(Uint8List(32)), throwsFormatException);
  });

  test('rejects a truncated JPEG dimension segment', () {
    final broken = jpeg(4608, 3456)..[13] = 200;
    expect(() => boundedFinderPhotoType(broken), throwsFormatException);
  });
}
