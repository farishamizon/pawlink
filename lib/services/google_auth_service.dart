
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../firebase_environment.dart';

class GoogleAuthService {
  static Future<UserCredential> signInWithGoogle() async {
    if (useFirebaseEmulators) {
      throw FirebaseAuthException(
        code: 'operation-not-allowed',
        message: 'Use a test email account in Local Testing mode.',
      );
    }
    if (kIsWeb) {
      return FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
    }
    final googleSignIn = GoogleSignIn.instance;
    if (useStagingFirebase) {
      const serverClientId = String.fromEnvironment(
        'STAGING_GOOGLE_SERVER_CLIENT_ID',
      );
      if (!RegExp(
        r'^546698792338-[a-z0-9]+\.apps\.googleusercontent\.com$',
      ).hasMatch(serverClientId)) {
        throw FirebaseAuthException(
          code: 'operation-not-allowed',
          message: 'Google Sign-In is unavailable on this staging build.',
        );
      }
      await googleSignIn.initialize(serverClientId: serverClientId);
    } else {
      await googleSignIn.initialize();
    }

    final googleAccount = await googleSignIn.authenticate();

    final googleAuthentication = googleAccount.authentication;

    final credential = GoogleAuthProvider.credential(
      idToken: googleAuthentication.idToken,
    );

    return FirebaseAuth.instance.signInWithCredential(credential);
  }
}
