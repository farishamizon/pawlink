import '../theme/pawlink_brand.dart';
import '../theme/pawlink_style.dart';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'login_screen.dart';
import 'dashboard_screen.dart';
import '../services/notification_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkLoginSession();
  }

  Future<void> _checkLoginSession() async {
    // Keep the splash screen visible for at least 3 seconds.
    final splashDelay = Future.delayed(
      const Duration(seconds: 3),
    );

    bool shouldOpenDashboard = false;

    try {
      final prefs = await SharedPreferences.getInstance();
      final rememberMe = prefs.getBool('remember_me') ?? false;

      final auth = FirebaseAuth.instance;
      final user = auth.currentUser;

      if (rememberMe && user != null) {
        await user.reload();

        final refreshedUser = auth.currentUser;


        if (refreshedUser != null && refreshedUser.emailVerified) {
          await NotificationService.registerDevice();
          shouldOpenDashboard = true;
        } else {
          await NotificationService.unregisterDevice();
          await auth.signOut();
        }
      } else if (user != null) {
        // Firebase persists sessions by default.
        // Clear the session when Remember Me is disabled.
        await NotificationService.unregisterDevice();
        await auth.signOut();
      }

    } catch (e) {
      debugPrint('Session check error: $e');

      // Do not open the dashboard if session verification fails.
      shouldOpenDashboard = false;
    }

    await splashDelay;

    if (!mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => shouldOpenDashboard
            ? const DashboardScreen()
            : const LoginScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: PawLinkStyle.midnight,
        child: const SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PawLinkMark(size: 104),
              SizedBox(height: 24),
              PawLinkWordmark(fontSize: 32),
              SizedBox(height: 10),
              Text(
                pawLinkTagline,
                style: TextStyle(color: PawLinkStyle.ivory, fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
