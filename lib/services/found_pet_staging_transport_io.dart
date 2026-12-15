import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../firebase_environment.dart';
import 'found_pet_staging_transport_stub.dart' as stub;

Future<void> putStagingAttachment(
  Map<String, dynamic> grant,
  Uint8List bytes,
) => stub.putStagingAttachment(grant, bytes);

Future<Uint8List> readStagingAttachment(
  String reportId,
  String attachmentId, {
  required bool video,
}) async {
  const unavailable = 'The report attachment was unavailable.';
  const deadline = Duration(seconds: 30);
  if (!Platform.isAndroid) throw StateError(unavailable);
  verifyCloudMediaEnvironment();
  final auth = FirebaseAuth.instance;
  final user = auth.currentUser;
  final token = await user?.getIdToken();
  final attestation = await FirebaseAppCheck.instance.getToken();
  if (user == null ||
      token == null ||
      attestation == null ||
      auth.currentUser?.uid != user.uid) {
    throw StateError(unavailable);
  }

  final client = HttpClient()..connectionTimeout = deadline;
  try {
    return await (() async {
      final request = await client.postUrl(cloudMediaReader);
      request.followRedirects = false;
      request.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
        ..set('X-Firebase-AppCheck', attestation);
      request.write(
        jsonEncode({'reportId': reportId, 'attachmentId': attachmentId}),
      );
      final response = await request.close();
      final size = response.contentLength;
      if (response.statusCode != HttpStatus.ok ||
          size < 1 ||
          size > (video ? 20000000 : 5000000) ||
          response.headers.contentType?.mimeType !=
              (video ? 'video/mp4' : 'image/jpeg')) {
        throw StateError(unavailable);
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > size) throw StateError(unavailable);
        bytes.add(chunk);
      }
      if (bytes.length != size || auth.currentUser?.uid != user.uid) {
        throw StateError(unavailable);
      }
      return bytes.takeBytes();
    })().timeout(deadline);
  } finally {
    client.close(force: true);
  }
}
