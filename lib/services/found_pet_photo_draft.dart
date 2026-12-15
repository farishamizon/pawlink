import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';

import '../firebase_environment.dart';
import 'found_pet_media_transport_stub.dart'
    if (dart.library.io) 'found_pet_media_transport_io.dart';
import 'found_pet_staging_transport_stub.dart'
    if (dart.library.io) 'found_pet_staging_transport_io.dart'
    if (dart.library.js_interop) 'found_pet_staging_transport_web.dart';

class FoundPetPhotoDraft {
  FoundPetPhotoDraft(this._functions);

  static const maxPhotos = 3;
  static const maxBytes = 5000000;
  static const maxVideoBytes = 20000000;
  static const maxCombinedBytes = 35000000;

  final FirebaseFunctions _functions;
  String? _key;
  String? _contents;
  List<Uint8List> _selected = [];

  Future<void> cancel() async {
    final key = _key;
    _key = null;
    _contents = null;
    _selected = [];
    if (key == null) return;
    try {
      await _functions
          .httpsCallable(
            useCloudMedia
                ? cloudMediaFunction('cancel')
                : 'cancelFoundPetPhotos',
          )
          .call<dynamic>({'draftKey': key});
    } on FirebaseFunctionsException {
      // The server also expires drafts if the client cannot cancel them.
    }
  }

  Future<bool> submit(
    Map<String, dynamic> report,
    List<Uint8List> photos,
    void Function(String) progress, {
    Uint8List? video,
  }) async {
    final sizes = photos.map((photo) => photo.length).toList();
    final selected = [...photos, ?video];
    final contents = jsonEncode([report, sizes, video?.length]);
    if (_contents != contents ||
        _selected.length != selected.length ||
        List.generate(
          selected.length,
          (i) => i,
        ).any((i) => !identical(_selected[i], selected[i]))) {
      await cancel();
      final random = Random.secure();
      _key = List.generate(
        32,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      _contents = contents;
      _selected = selected;
    }
    final key = _key!;
    if (useCloudMedia) {
      return _submitCloud(report, photos, video, key, progress);
    }
    progress('Preparing attachments…');
    final reservation = await _functions
        .httpsCallable('reserveFoundPetPhotos')
        .call<Map<String, dynamic>>({
          'draftKey': key,
          'report': report,
          'sizes': sizes,
          if (video != null) 'videoSize': video.length,
        });
    if (reservation.data['committedReportId'] is String) return true;
    for (var index = 0; index < photos.length; index++) {
      progress('Uploading photo ${index + 1} of ${photos.length}…');
      try {
        await _functions.httpsCallable('uploadFoundPetPhoto').call<dynamic>({
          'draftKey': key,
          'index': index,
          'image': base64Encode(photos[index]),
        });
      } on FirebaseFunctionsException catch (error) {
        if (error.code != 'invalid-argument') rethrow;
        throw FirebaseFunctionsException(
          code: error.code,
          message:
              'Photo ${index + 1}: ${error.message ?? 'Invalid image.'} Remove it to continue.',
        );
      }
    }
    if (video != null) {
      progress('Uploading and validating video…');
      await _functions
          .httpsCallable(
            'uploadFoundPetVideo',
            options: HttpsCallableOptions(
              timeout: const Duration(seconds: 120),
            ),
          )
          .call<dynamic>({'draftKey': key, 'video': base64Encode(video)});
    }
    progress('Sending report…');
    final result = await _functions
        .httpsCallable('finalizeFoundPetPhotos')
        .call<Map<String, dynamic>>({'draftKey': key});
    return result.data['success'] == true;
  }

  String _photoType(Uint8List photo) {
    if (photo.length >= 3 &&
        photo[0] == 255 &&
        photo[1] == 216 &&
        photo[2] == 255) {
      return 'image/jpeg';
    }
    if (photo.length >= 8 &&
        photo[0] == 137 &&
        photo[1] == 80 &&
        photo[2] == 78 &&
        photo[3] == 71) {
      return 'image/png';
    }
    if (photo.length >= 12 &&
        String.fromCharCodes(photo.take(4)) == 'RIFF' &&
        String.fromCharCodes(photo.skip(8).take(4)) == 'WEBP') {
      return 'image/webp';
    }
    throw const FormatException('Choose a JPEG, PNG or WebP photo.');
  }

  String _videoType(Uint8List video) {
    if (video.length >= 12 &&
        String.fromCharCodes(video.skip(4).take(4)) == 'ftyp') {
      return 'video/mp4';
    }
    if (video.length >= 4 &&
        video[0] == 26 &&
        video[1] == 69 &&
        video[2] == 223 &&
        video[3] == 163) {
      return 'video/webm';
    }
    throw const FormatException('Choose an MP4, MOV or WebM video.');
  }

  Future<bool> _submitCloud(
    Map<String, dynamic> report,
    List<Uint8List> photos,
    Uint8List? video,
    String key,
    void Function(String) progress,
  ) async {
    verifyCloudMediaEnvironment();
    progress('Preparing secure uploads…');
    final files = <String, Uint8List>{
      for (var i = 0; i < photos.length; i++) 'slot$i': photos[i],
      'slot3': ?video,
    };
    final reservation = await _functions
        .httpsCallable(cloudMediaFunction('reserve'))
        .call<Map<String, dynamic>>({
          'draftKey': key,
          'report': report,
          'attachments': [
            for (final photo in photos)
              {'size': photo.length, 'contentType': _photoType(photo)},
            if (video != null)
              {'size': video.length, 'contentType': _videoType(video)},
          ],
        });
    if (reservation.data['committedReportId'] is String) return true;
    final uploads = reservation.data['uploads'];
    if (reservation.data['processing'] != true) {
      if (uploads is! List || uploads.length != files.length) {
        throw const FormatException('The upload reservation was incomplete.');
      }
      for (final upload in uploads) {
        final grant = Map<String, dynamic>.from(upload as Map);
        final bytes = files.remove(grant['id']);
        if (bytes == null) {
          throw const FormatException('Unknown upload reservation.');
        }
        progress('Uploading attachments…');
        await putStagingAttachment(grant, bytes);
      }
    }
    progress('Verifying attachments and sending your report…');
    final finalize = _functions.httpsCallable(cloudMediaFunction('finalize'));
    final status = _functions.httpsCallable(cloudMediaFunction('status'));
    final queued = await finalize.call<Map<String, dynamic>>({'draftKey': key});
    if (queued.data['success'] == true) return true;
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      if (_key != key) return false;
      final result = await status.call<Map<String, dynamic>>({'draftKey': key});
      if (result.data['success'] == true) return true;
      if (result.data['processing'] != true) return false;
    }
    return false;
  }

  static Future<Uint8List> read(
    FirebaseFunctions functions,
    String reportId,
    String attachmentId, {
    bool video = false,
  }) async {
    if (useCloudMedia) {
      return readStagingAttachment(reportId, attachmentId, video: video);
    }
    final androidResult = readDemoAndroidAttachment(
      reportId,
      attachmentId,
      video: video,
      maxResponseBytes: _maxEncodedBytes(video) + 1024,
    );
    if (androidResult != null) {
      return decodeAttachment(await androidResult, video: video);
    }
    final result = await functions
        .httpsCallable(video ? 'readFoundPetVideo' : 'readFoundPetPhoto')
        .call<Map<String, dynamic>>({
          'reportId': reportId,
          'attachmentId': attachmentId,
        });
    return decodeAttachment(
      result.data[video ? 'video' : 'image'],
      video: video,
    );
  }

  static int _maxEncodedBytes(bool video) =>
      (((video ? maxVideoBytes : maxBytes) + 2) ~/ 3) * 4;

  static Uint8List decodeAttachment(Object? encoded, {required bool video}) {
    if (encoded is! String ||
        encoded.isEmpty ||
        encoded.length > _maxEncodedBytes(video)) {
      throw const FormatException('Invalid report attachment size');
    }
    final bytes = base64Decode(encoded);
    if (bytes.isEmpty || bytes.length > (video ? maxVideoBytes : maxBytes)) {
      throw const FormatException('Invalid report attachment size');
    }
    return bytes;
  }
}
