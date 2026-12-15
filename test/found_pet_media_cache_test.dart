import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/services/found_pet_photo_draft.dart';
import 'package:pawlink/services/found_pet_video_cache.dart';

void main() {
  test('attachment responses enforce the exact decoded size limit', () {
    for (final video in [false, true]) {
      final limit = video
          ? FoundPetPhotoDraft.maxVideoBytes
          : FoundPetPhotoDraft.maxBytes;
      final valid = base64Encode(Uint8List(limit));
      final oversized = base64Encode(Uint8List(limit + 1));
      expect(oversized.length, valid.length);
      expect(
        FoundPetPhotoDraft.decodeAttachment(valid, video: video).length,
        limit,
      );
      for (final invalid in [null, '', 'invalid!', oversized]) {
        expect(
          () => FoundPetPhotoDraft.decodeAttachment(invalid, video: video),
          throwsFormatException,
        );
      }
    }
  });

  group('private video cache', () {
    late Directory root;
    late FoundPetVideoCache cache;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('pawlink-cache-test-');
      cache = FoundPetVideoCache(root);
    });

    tearDown(() => root.delete(recursive: true));

    test('removes individual files and sweeps stale sessions only', () async {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final unrelated = await File(
        '${root.path}${Platform.pathSeparator}unrelated',
      ).writeAsBytes(bytes);
      final first = await cache.write(bytes);
      final second = await cache.write(bytes);
      expect(first.parent.path, isNot(second.parent.path));
      expect(await first.readAsBytes(), bytes);
      await FoundPetVideoCache.remove(first.parent);
      expect(await first.exists(), isFalse);
      expect(await second.exists(), isTrue);
      await cache.clearPreviousSession();
      expect(await second.exists(), isFalse);
      expect(await unrelated.exists(), isTrue);
    });

    test('rejects invalid sizes before creating a cache file', () async {
      for (final size in [0, FoundPetPhotoDraft.maxVideoBytes + 1]) {
        await expectLater(cache.write(Uint8List(size)), throwsFormatException);
      }
      expect(await root.list().isEmpty, isTrue);
    });
  });
}
