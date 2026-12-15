import 'dart:typed_data';

const finderPhotoInputLimit = 24000000;
const finderPhotoDimension = 1600;
const _pixelLimit = 40000000;

/// Bounds ordinary JPEG, PNG and WebP inputs before asking the browser to
/// decode them. The server still validates the normalized attachment.
String boundedFinderPhotoType(Uint8List bytes) {
  ({int width, int height, String mime})? image;
  if (bytes.length >= 24 && bytes.length <= finderPhotoInputLimit) {
    final data = ByteData.sublistView(bytes);
    if (data.getUint32(0) == 0x89504e47 &&
        data.getUint32(4) == 0x0d0a1a0a &&
        data.getUint32(8) == 13 &&
        data.getUint32(12) == 0x49484452) {
      image = (
        width: data.getUint32(16),
        height: data.getUint32(20),
        mime: 'image/png',
      );
    } else if (data.getUint16(0) == 0xffd8) {
      for (var offset = 2; offset + 4 <= bytes.length;) {
        if (bytes[offset++] != 0xff) break;
        while (offset < bytes.length && bytes[offset] == 0xff) {
          offset++;
        }
        if (offset + 3 > bytes.length) break;
        final marker = bytes[offset++];
        final length = data.getUint16(offset);
        if (length < 2 ||
            offset + length > bytes.length ||
            marker == 0xda ||
            marker == 0xd9) {
          break;
        }
        if (const {0xc0, 0xc1, 0xc2}.contains(marker) && length >= 8) {
          image = (
            width: data.getUint16(offset + 5),
            height: data.getUint16(offset + 3),
            mime: 'image/jpeg',
          );
          break;
        }
        offset += length;
      }
    } else if (bytes.length >= 30 &&
        data.getUint32(0) == 0x52494646 &&
        data.getUint32(8) == 0x57454250) {
      final tag = data.getUint32(12);
      if (tag == 0x56503858 && bytes[20] & 2 == 0) {
        int dimension(int i) =>
            1 + bytes[i] + (bytes[i + 1] << 8) + (bytes[i + 2] << 16);
        image = (
          width: dimension(24),
          height: dimension(27),
          mime: 'image/webp',
        );
      } else if (tag == 0x56503820 &&
          bytes[23] == 0x9d &&
          bytes[24] == 1 &&
          bytes[25] == 0x2a) {
        image = (
          width: data.getUint16(26, Endian.little) & 0x3fff,
          height: data.getUint16(28, Endian.little) & 0x3fff,
          mime: 'image/webp',
        );
      } else if (tag == 0x5650384c && bytes[20] == 0x2f) {
        final dimensions = data.getUint32(21, Endian.little);
        image = (
          width: 1 + (dimensions & 0x3fff),
          height: 1 + ((dimensions >> 14) & 0x3fff),
          mime: 'image/webp',
        );
      }
    }
  }
  if (image == null ||
      image.width <= 0 ||
      image.height <= 0 ||
      image.width > _pixelLimit ~/ image.height) {
    throw const FormatException('Unsupported or oversized photo.');
  }
  return image.mime;
}
