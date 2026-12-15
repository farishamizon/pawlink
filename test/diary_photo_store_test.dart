import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/services/diary_photo_store.dart';

void main() {
  test('only bounded JPEG, PNG, and WebP signatures are accepted', () {
    expect(
      DiaryPhotoStore.imageExtension(Uint8List.fromList([255, 216, 255])),
      'jpg',
    );
    expect(
      DiaryPhotoStore.imageExtension(
        Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
      ),
      'png',
    );
    expect(
      DiaryPhotoStore.imageExtension(
        Uint8List.fromList('RIFF0000WEBP'.codeUnits),
      ),
      'webp',
    );
    expect(
      DiaryPhotoStore.imageExtension(Uint8List.fromList('GIF89a'.codeUnits)),
      isNull,
    );
    expect(DiaryPhotoStore.imageExtension(Uint8List(0)), isNull);
    final atLimit = Uint8List(diaryPhotoLimit)..setAll(0, [255, 216, 255]);
    expect(DiaryPhotoStore.imageExtension(atLimit), isNull);
  });

  test('only scoped object paths can be loaded or passed to cleanup', () {
    const photo = 'diary_photos/pet/entry/abcdefghijklmnopqrst.png';
    const entry = {
      'photoPaths': [
        photo,
        photo,
        'https://example.test/tokenized-image.png',
        'pet_photos/pet/profile.jpg',
        'diary_photos/other/entry/abcdefghijklmnopqrst.png',
        'diary_photos/pet/other/abcdefghijklmnopqrst.png',
        'diary_photos/pet/entry/nested/abcdefghijklmnopqrst.png',
      ],
    };
    expect(DiaryPhotoStore.paths(entry, 'photoPaths', 'pet', 'entry'), [photo]);
    expect(DiaryPhotoStore.paths({}, 'photoPaths', 'pet', 'entry'), isEmpty);
  });
}
