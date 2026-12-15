import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:web/web.dart' as web;

import '../firebase_environment.dart';

Future<void> putStagingAttachment(
  Map<String, dynamic> grant,
  Uint8List bytes,
) async {
  verifyCloudMediaEnvironment();
  final url = Uri.tryParse(grant['url'] as String? ?? '');
  final headers = grant['headers'];
  final approvedPath = RegExp(
    '^/$cloudMediaProject-evidence-raw/incoming/[a-f0-9]{64}/slot[0-3]\$',
  );
  if (url == null ||
      url.scheme != 'https' ||
      url.host != 'storage.googleapis.com' ||
      url.port != 443 ||
      url.userInfo.isNotEmpty ||
      !approvedPath.hasMatch(url.path) ||
      headers is! Map ||
      headers['content-type'] is! String ||
      headers['x-goog-content-length-range'] !=
          '${bytes.length},${bytes.length}' ||
      headers['x-goog-if-generation-match'] != '0') {
    throw const FormatException('Invalid staging upload grant.');
  }
  final requestHeaders = web.Headers()
    ..set('Content-Type', headers['content-type'] as String)
    ..set('x-goog-content-length-range', '${bytes.length},${bytes.length}')
    ..set('x-goog-if-generation-match', '0');
  final response = await web.window
      .fetch(
        url.toString().toJS,
        web.RequestInit(
          method: 'PUT',
          headers: requestHeaders,
          body: bytes.toJS,
          credentials: 'omit',
          redirect: 'error',
        ),
      )
      .toDart
      .timeout(const Duration(seconds: 75));
  if (!response.ok && response.status != 412) {
    throw StateError('The attachment could not be uploaded.');
  }
}

Future<Uint8List> readStagingAttachment(
  String reportId,
  String attachmentId, {
  required bool video,
}) async {
  verifyCloudMediaEnvironment();
  final auth = FirebaseAuth.instance;
  final user = auth.currentUser;
  final token = await user?.getIdToken();
  final attestation = await FirebaseAppCheck.instance.getToken();
  if (user == null ||
      token == null ||
      attestation == null ||
      auth.currentUser?.uid != user.uid) {
    throw StateError('Sign in to view this attachment.');
  }
  final headers = web.Headers()
    ..set('Content-Type', 'application/json')
    ..set('Authorization', 'Bearer $token')
    ..set('X-Firebase-AppCheck', attestation);
  final response = await web.window
      .fetch(
        cloudMediaReader.toString().toJS,
        web.RequestInit(
          method: 'POST',
          headers: headers,
          body: jsonEncode({'reportId': reportId, 'attachmentId': attachmentId})
              .toJS,
          credentials: 'omit',
          redirect: 'error',
          cache: 'no-store',
        ),
      )
      .toDart
      .timeout(const Duration(seconds: 30));
  final max = video ? 20000000 : 5000000;
  final size = int.tryParse(response.headers.get('content-length') ?? '');
  if (!response.ok ||
      size == null ||
      size < 1 ||
      size > max ||
      response.headers.get('content-type') !=
          (video ? 'video/mp4' : 'image/jpeg')) {
    throw StateError('The report attachment was unavailable.');
  }
  final body = await response.arrayBuffer().toDart.timeout(
    const Duration(seconds: 30),
  );
  final bytes = body.toDart.asUint8List();
  if (bytes.length != size || auth.currentUser?.uid != user.uid) {
    throw StateError('The report attachment was unavailable.');
  }
  return bytes;
}
