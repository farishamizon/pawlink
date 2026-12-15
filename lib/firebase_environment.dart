import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const useFirebaseEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
const useStagingFirebase = bool.fromEnvironment('USE_STAGING_FIREBASE');
const useStagingCloudMedia =
    useStagingFirebase && bool.fromEnvironment('USE_STAGING_CLOUD_MEDIA');
const enableProductionCloudMedia = bool.fromEnvironment(
  'USE_PRODUCTION_CLOUD_MEDIA',
);
const useCloudMedia = useStagingCloudMedia || enableProductionCloudMedia;
const foundPetMediaAvailable = useFirebaseEmulators || useCloudMedia;
const _stagingProject = 'pawlink-staging-2026';
const _productionProject = 'pawlink-29be6';
const _stagingHost = '$_stagingProject.web.app';
const stagingAppCheckSiteKey = String.fromEnvironment('STAGING_APP_CHECK_KEY');
bool get isStagingWebHost => kIsWeb && Uri.base.host == _stagingHost;
String get cloudMediaProject =>
    useStagingCloudMedia ? _stagingProject : _productionProject;
String cloudMediaFunction(String action) =>
    '$action${useStagingCloudMedia ? 'Staging' : 'Production'}FoundPetMedia';
Uri get cloudMediaReader => Uri.https(
  'asia-southeast1-$cloudMediaProject.cloudfunctions.net',
  '/${cloudMediaFunction('read')}',
);

void verifyCloudMediaEnvironment() {
  if (!useCloudMedia ||
      Firebase.app().options.projectId != cloudMediaProject ||
      (kIsWeb && Uri.base.origin != 'https://$cloudMediaProject.web.app')) {
    throw StateError('Invalid PawLink media environment.');
  }
}

const _demoProject = 'demo-pawlink';
const _demoBucket = '$_demoProject.appspot.com';
const _loopback = '127.0.0.1';
const _webPort = 7357;
const _storagePort = 9199;
const _region = 'asia-southeast1';

String get _emulatorHost =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? '10.0.2.2'
    : _loopback;

Future<void> initializeStagingFirebase() async {
  const apiKey = String.fromEnvironment('STAGING_FIREBASE_API_KEY');
  const appId = String.fromEnvironment('STAGING_FIREBASE_APP_ID');
  final validPlatform = kIsWeb
      ? Uri.base.origin == 'https://$_stagingHost' &&
            appId.startsWith('1:546698792338:web:') &&
            stagingAppCheckSiteKey.isNotEmpty
      : defaultTargetPlatform == TargetPlatform.android &&
            appId.startsWith('1:546698792338:android:');
  if (useFirebaseEmulators ||
      apiKey.isEmpty ||
      !validPlatform ||
      Firebase.apps.isNotEmpty) {
    throw StateError('Invalid PawLink staging configuration.');
  }
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: '546698792338',
      projectId: _stagingProject,
      authDomain: '$_stagingProject.firebaseapp.com',
      storageBucket: '$_stagingProject.firebasestorage.app',
    ),
  );
}

Future<void> initializeDemoFirebase() async {
  final platform = kIsWeb
      ? 'web'
      : switch (defaultTargetPlatform) {
          TargetPlatform.android => 'android',
          TargetPlatform.macOS => 'ios',
          _ => throw UnsupportedError(
            'Local Firebase testing supports web, Android emulator, and macOS.',
          ),
        };

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
    await const MethodChannel('pawlink/local_firebase')
        .invokeMethod<void>('disableMessagingAutoInit');
  }

  final app = await Firebase.initializeApp(
    options: FirebaseOptions(
      apiKey: 'AIzaSyPawLinkLocalTestingOnly000000000',
      appId: '1:123456789012:$platform:0123456789abcdef',
      messagingSenderId: '123456789012',
      projectId: _demoProject,
      storageBucket: _demoBucket,
    ),
  );
  if (app.options.projectId != _demoProject ||
      app.options.storageBucket != _demoBucket ||
      Firebase.apps.any((app) => app.options.projectId != _demoProject)) {
    throw StateError('Unexpected Firebase app configuration in local mode.');
  }

  final host = _emulatorHost;
  await FirebaseAuth.instance.useAuthEmulator(host, 9099);
  FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
  FirebaseFunctions.instanceFor(region: _region)
      .useFunctionsEmulator(host, 5001);
  await FirebaseStorage.instance.useStorageEmulator(host, _storagePort);
}

String publicPetLink(String publicId) {
  if (useStagingFirebase) {
    return Uri.https(_stagingHost, '/pet/$publicId').toString();
  }
  if (!useFirebaseEmulators) {
    return 'https://pawlink-29be6.web.app/pet/$publicId';
  }
  return Uri(
    scheme: 'http',
    host: _loopback,
    port: _webPort,
    pathSegments: ['', 'pet', publicId],
  ).toString();
}

String? publicPetIdFrom(Uri uri) {
  if (!kIsWeb) return null;
  final segments = uri.pathSegments;
  if (segments.length != 2 ||
      segments.first != 'pet' ||
      segments.last.isEmpty) {
    return null;
  }
  return segments.last;
}

String petPhotoUrl(String url) {
  if (!useFirebaseEmulators) return url;

  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'http' ||
      uri.userInfo.isNotEmpty ||
      uri.port != _storagePort ||
      !const {_loopback, 'localhost', '10.0.2.2'}.contains(uri.host) ||
      !uri.path.startsWith('/v0/b/$_demoBucket/o/')) {
    return '';
  }
  return uri.replace(host: _emulatorHost).toString();
}
