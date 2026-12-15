import 'dart:typed_data';

Future<void> putStagingAttachment(
  Map<String, dynamic> grant,
  Uint8List bytes,
) => throw UnsupportedError('Staging media uploads require the web app.');

Future<Uint8List> readStagingAttachment(
  String reportId,
  String attachmentId, {
  required bool video,
}) => throw UnsupportedError('Staging media retrieval requires the web app.');
