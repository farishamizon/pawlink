
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'login_screen.dart';
import 'dashboard_screen.dart';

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
          shouldOpenDashboard = true;
        } else {
          await auth.signOut();
        }
      } else if (user != null) {
        // Firebase persists sessions by default.
        // Clear the session when Remember Me is disabled.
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
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF8174F2),
              Color(0xFF6254DD),
            ],
          ),
        ),
        child: const SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.pets,
                size: 82,
                color: Colors.white,
              ),
              SizedBox(height: 24),
              Text(
                'PawLink',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 42,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 10),
              Text(
                'Pet Care. Connected.',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 18,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
