import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../firebase_environment.dart';

Future<Object?>? readDemoAndroidAttachment(
  String reportId,
  String attachmentId, {
  required bool video,
  required int maxResponseBytes,
}) {
  if (!Platform.isAndroid) return null;
  return _read(reportId, attachmentId, video, maxResponseBytes);
}

Future<Object?> _read(
  String reportId,
  String attachmentId,
  bool video,
  int maxResponseBytes,
) async {
  if (!useFirebaseEmulators ||
      Firebase.app().options.projectId != 'demo-pawlink') {
    throw StateError('Android demo media is unavailable');
  }

  final auth = FirebaseAuth.instance;
  final user = auth.currentUser;
  final token = await user?.getIdToken();
  if (user == null || token == null || auth.currentUser?.uid != user.uid) {
    throw StateError('Sign in to view this attachment');
  }

  // Use the callable HTTP protocol locally because the Android FlutterFire
  // client can fail before reaching the Functions emulator. The same server
  // handler still authenticates the token and checks current ownership.
  final endpoint = video ? 'readFoundPetVideo' : 'readFoundPetPhoto';
  final uri = Uri.http(
    '10.0.2.2:5001',
    '/demo-pawlink/asia-southeast1/$endpoint',
  );
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..findProxy = (_) => 'DIRECT';
  try {
    return await (() async {
      final request = await client.postUrl(uri);
      request
        ..followRedirects = false
        ..headers.contentType = ContentType.json
        ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $token')
        ..write(
          jsonEncode({
            'data': {'reportId': reportId, 'attachmentId': attachmentId},
          }),
        );
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok ||
          response.contentLength > maxResponseBytes) {
        throw StateError('Report attachment request was rejected');
      }

      final body = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (body.length + chunk.length > maxResponseBytes) {
          throw const FormatException('Invalid report attachment size');
        }
        body.add(chunk);
      }
      if (auth.currentUser?.uid != user.uid) {
        throw StateError('Account changed');
      }
      final payload = jsonDecode(utf8.decode(body.takeBytes()));
      final result = payload is Map ? payload['result'] : null;
      return result is Map ? result[video ? 'video' : 'image'] : null;
    })().timeout(const Duration(seconds: 30));
  } finally {
    client.close(force: true);
  }
}
