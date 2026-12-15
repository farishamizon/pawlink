import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'firebase_environment.dart';
import 'firebase_options.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/found_pet_video_player.dart';
import 'screens/public_pet_web_screen.dart';
import 'screens/splash_screen.dart';
import 'services/notification_service.dart';
import 'theme/pawlink_style.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (isStagingWebHost && !useStagingFirebase) {
    throw StateError('The staging host requires a staging build.');
  }
  if (enableProductionCloudMedia &&
      (useStagingFirebase || useFirebaseEmulators)) {
    throw StateError('Production media requires the production environment.');
  }

  if (useStagingFirebase) {
    await initializeStagingFirebase();
    if (kIsWeb) {
      await FirebaseAppCheck.instance.activate(
        providerWeb: ReCaptchaEnterpriseProvider(stagingAppCheckSiteKey),
      );
    } else {
      await FirebaseAppCheck.instance.activate();
      await clearPreviousFoundPetVideos();
      await NotificationService.initialize();
    }
  } else if (useFirebaseEmulators) {
    await initializeDemoFirebase();
    await clearPreviousFoundPetVideos();
  } else {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    if (enableProductionCloudMedia) verifyCloudMediaEnvironment();

    if (kIsWeb) {
      await FirebaseAppCheck.instance.activate(
        providerWeb: ReCaptchaEnterpriseProvider(
          '6LdP-wQuAAAAACQi1dgGk3OlE1KH7NRGT69tPjzv',
        ),
      );
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      if (enableProductionCloudMedia) {
        await FirebaseAppCheck.instance.activate();
        await clearPreviousFoundPetVideos();
      }
      await NotificationService.initialize();
    }
  }

  runApp(const PawLinkApp());
}

class PawLinkApp extends StatelessWidget {
  const PawLinkApp({super.key});

  @override
  Widget build(BuildContext context) {
    final publicId = publicPetIdFrom(Uri.base);
    final isAdminRoute =
        kIsWeb && (Uri.base.path == '/admin' || Uri.base.path == '/admin/');

    return MaterialApp(
      title: 'PawLink',
      debugShowCheckedModeBanner: false,
      theme: isAdminRoute
          ? ThemeData(useMaterial3: true, colorScheme: PawLinkStyle.colors)
          : PawLinkStyle.theme,
      builder: useFirebaseEmulators
          ? (context, child) => Stack(
              children: [
                child!,
                const PositionedDirectional(
                  end: 8,
                  bottom: 8,
                  child: SafeArea(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xFF263238),
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Text(
                            'LOCAL TESTING',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : null,
      home: isAdminRoute
          ? const AdminDashboardScreen()
          : publicId == null
          ? const SplashScreen()
          : PublicPetWebScreen(publicId: publicId),
    );
  }
}
