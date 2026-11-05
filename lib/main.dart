
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';

import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'screens/public_pet_web_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
  options: DefaultFirebaseOptions.currentPlatform,
);

// Activate App Check for PawLink Web.
if (kIsWeb) {
  await FirebaseAppCheck.instance.activate(
    providerWeb: ReCaptchaEnterpriseProvider(
      '6LdP-wQuAAAAACQi1dgGk3OlE1KH7NRGT69tPjzv',
    ),
  );
}

runApp(const PawLinkApp());
}

class PawLinkApp extends StatelessWidget {
  const PawLinkApp({super.key});

  @override
  Widget build(BuildContext context) {
    final uri = Uri.base;

    final isPublicPetPage = kIsWeb &&
        uri.pathSegments.length == 2 &&
        uri.pathSegments[0] == 'pet' &&
        uri.pathSegments[1].isNotEmpty;

    return MaterialApp(
      title: 'PawLink',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true),

      // Public finder opens the pet page directly.
      // Android users continue to the normal splash screen.
      home: isPublicPetPage
          ? PublicPetWebScreen(
              publicId: uri.pathSegments[1],
            )
          : const SplashScreen(),
    );
  }
}
