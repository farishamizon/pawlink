import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_environment.dart';

class NotificationService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;

  static final FirebaseFunctions _functions = FirebaseFunctions.instanceFor(
    region: 'asia-southeast1',
  );

  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static bool get _isSupported =>
      !useFirebaseEmulators &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  static bool _isLoggingOut = false;
  static bool _sessionActive = false;

  // Serialize token operations to avoid overlapping
  // registration and removal.
  static Future<void> _operationQueue = Future<void>.value();

  static Future<void> _enqueue(Future<void> Function() operation) {
    final next = _operationQueue.then((_) => operation());

    _operationQueue = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    return next;
  }

  static String _tokenKey(String uid) => 'pawlink_registered_tokens_$uid';

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'pawlink_alerts',
    'PawLink Alerts',
    description: 'Pet care reminders and important PawLink alerts.',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );

  // ==========================================
  // INITIALIZE NOTIFICATION SERVICE
  // ==========================================

  static Future<void> initialize() async {
    if (!_isSupported) return;

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );

    const initializationSettings = InitializationSettings(
      android: androidSettings,
    );

    await _localNotifications.initialize(settings: initializationSettings);

    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);

    await _messaging.requestPermission(alert: true, badge: true, sound: true);

    FirebaseMessaging.onMessage.listen(_showForegroundNotification);

    _messaging.onTokenRefresh.listen((newToken) async {
      if (_isLoggingOut || !_sessionActive) return;

      final user = FirebaseAuth.instance.currentUser;

      if (user == null || !user.emailVerified) return;

      await _enqueue(() async {
        if (_isLoggingOut || !_sessionActive) return;

        if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
          return;
        }

        try {
          final currentToken = await _messaging.getToken();

          if (currentToken == null || currentToken.isEmpty) {
            return;
          }

          await _registerToken(user.uid, currentToken);
        } catch (e) {
          debugPrint('PawLink: Token refresh failed.');
        }
      });
    });
  }

  // ==========================================
  // REGISTER DEVICE
  // ==========================================

  static Future<void> registerDevice() async {
    if (!_isSupported || _isLoggingOut) return;

    final user = FirebaseAuth.instance.currentUser;

    if (user == null || !user.emailVerified) return;

    await _enqueue(() async {
      if (_isLoggingOut) return;

      if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return;
      }

      try {
        await _messaging.setAutoInitEnabled(true);

        final token = await _messaging.getToken();

        if (token == null || token.isEmpty) return;

        if (_isLoggingOut ||
            FirebaseAuth.instance.currentUser?.uid != user.uid) {
          return;
        }

        await _registerToken(user.uid, token);

        if (!_isLoggingOut) {
          _sessionActive = true;
        }
      } catch (e) {
        debugPrint('PawLink: Device registration failed.');
      }
    });
  }

  // ==========================================
  // REGISTER CURRENT TOKEN AND REMOVE OLD TOKENS
  // ==========================================

  static Future<void> _registerToken(String uid, String token) async {
    if (_isLoggingOut) return;

    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final key = _tokenKey(uid);

    final knownTokens = (prefs.getStringList(key) ?? <String>[]).toSet();

    // Track the token before calling the backend.
    knownTokens.add(token);

    await prefs.setStringList(key, knownTokens.toList());

    if (_isLoggingOut || FirebaseAuth.instance.currentUser?.uid != uid) {
      return;
    }

    await _functions.httpsCallable('registerDeviceToken').call({
      'token': token,
    });

    // Remove older tokens belonging to this installation.
    for (final oldToken in knownTokens.toList()) {
      if (oldToken == token) continue;

      if (_isLoggingOut || FirebaseAuth.instance.currentUser?.uid != uid) {
        break;
      }

      try {
        await _functions.httpsCallable('unregisterDeviceToken').call({
          'token': oldToken,
        });

        knownTokens.remove(oldToken);
      } catch (e) {
        debugPrint('PawLink: Old token cleanup failed.');
      }
    }

    await prefs.setStringList(key, knownTokens.toList());

    debugPrint('PawLink: Device registered successfully.');
  }

  // ==========================================
  // UNREGISTER DEVICE BEFORE LOGOUT
  // ==========================================

  static Future<void> unregisterDevice() async {
    if (!_isSupported) return;

    _isLoggingOut = true;
    _sessionActive = false;

    try {
      await _enqueue(() async {
        final user = FirebaseAuth.instance.currentUser;

        try {
          await _messaging.setAutoInitEnabled(false);
        } catch (e) {
          debugPrint('PawLink: FCM auto-init disable failed.');
        }

        if (user != null) {
          try {
            final prefs = await SharedPreferences.getInstance();

            final key = _tokenKey(user.uid);

            final knownTokens = (prefs.getStringList(key) ?? <String>[])
                .toSet();

            try {
              final currentToken = await _messaging.getToken();

              if (currentToken != null && currentToken.isNotEmpty) {
                knownTokens.add(currentToken);
              }
            } catch (e) {
              debugPrint('PawLink: Token retrieval failed.');
            }

            await prefs.setStringList(key, knownTokens.toList());

            for (final token in knownTokens.toList()) {
              if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
                break;
              }

              try {
                await _functions.httpsCallable('unregisterDeviceToken').call({
                  'token': token,
                });

                knownTokens.remove(token);
              } catch (e) {
                debugPrint('PawLink: Server token removal failed.');
              }
            }

            if (knownTokens.isEmpty) {
              await prefs.remove(key);
            } else {
              await prefs.setStringList(key, knownTokens.toList());
            }
          } catch (e) {
            debugPrint('PawLink: Token cleanup failed.');
          }
        }

        try {
          await _messaging.deleteToken();
        } catch (e) {
          debugPrint('PawLink: Device token deletion failed.');
        }

        try {
          await _localNotifications.cancelAll();
        } catch (e) {
          debugPrint('PawLink: Notification cleanup failed.');
        }
      });
    } finally {
      _isLoggingOut = false;
    }
  }

  // ==========================================
  // DISPLAY FOREGROUND NOTIFICATION
  // ==========================================

  static Future<void> _showForegroundNotification(RemoteMessage message) async {
    if (_isLoggingOut || !_sessionActive) return;

    if (FirebaseAuth.instance.currentUser == null) return;

    final notification = message.notification;

    if (notification == null) return;

    await _localNotifications.show(
      id: message.messageId.hashCode & 0x7fffffff,
      title: notification.title ?? 'PawLink',
      body: notification.body ?? 'You have a new notification.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'pawlink_alerts',
          'PawLink Alerts',
          channelDescription:
              'Pet care reminders and important PawLink alerts.',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
        ),
      ),
    );
  }
}
