import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'found_pet_photo_draft.dart';

class FoundPetVideoCache {
  FoundPetVideoCache(Directory cache)
    : _root = Directory(
        '${cache.path}${Platform.pathSeparator}found-pet-video',
      );

  final Directory _root;

  static Future<FoundPetVideoCache> open() async =>
      FoundPetVideoCache(await getTemporaryDirectory());

  // Only called at startup, before any viewer can create a file.
  Future<void> clearPreviousSession() => remove(_root);

  Future<File> write(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > FoundPetPhotoDraft.maxVideoBytes) {
      throw const FormatException('Invalid report video size');
    }
    await _root.create(recursive: true);
    final directory = await _root.createTemp('playback-');
    try {
      return await File('${directory.path}${Platform.pathSeparator}video.mp4')
          .writeAsBytes(bytes);
    } catch (_) {
      await remove(directory);
      rethrow;
    }
  }

  static Future<void> remove(Directory directory) async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // Android may have evicted the file already. A failed deletion can
      // also be retried by the startup sweep.
    }
  }
}
