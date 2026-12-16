
import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../firebase_options.dart';

// Handles notifications when the app is in the background.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(
    RemoteMessage message,
    ) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  print('Background notification received: ${message.messageId}');
}

class FcmService {
  static final FirebaseMessaging _messaging =
      FirebaseMessaging.instance;

  static StreamSubscription<User?>? _authSubscription;
  static StreamSubscription<String>? _tokenSubscription;

  static Future<void> initialize() async {
    // Register background handler.
    FirebaseMessaging.onBackgroundMessage(
      firebaseMessagingBackgroundHandler,
    );

    // Request notification permission.
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    print('FCM permission: ${settings.authorizationStatus}');

    // Handle foreground messages.
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      print('Foreground notification received!');
      print('Title: ${message.notification?.title}');
      print('Body: ${message.notification?.body}');
      print('Data: ${message.data}');
    });

    // Handle notification taps.
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      print('Notification opened: ${message.data}');
    });

    // Handle app opened from a terminated state.
    final initialMessage = await _messaging.getInitialMessage();

    if (initialMessage != null) {
      print('App opened from notification: ${initialMessage.data}');
    }

    // Save token whenever a user signs in.
    _authSubscription =
        FirebaseAuth.instance.authStateChanges().listen((user) async {
          if (user != null) {
            await _saveToken(user.uid);
          }
        });

    // Save token whenever Firebase refreshes it.
    _tokenSubscription = _messaging.onTokenRefresh.listen((token) async {
      final user = FirebaseAuth.instance.currentUser;

      if (user != null) {
        await _saveToken(user.uid, token);
      }
    });
  }

  static Future<void> _saveToken(
      String userId, [
        String? refreshedToken,
      ]) async {
    try {
      final token = refreshedToken ?? await _messaging.getToken();

      if (token == null || token.isEmpty) {
        print('FCM token unavailable.');
        return;
      }

      await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .set({
        'fcmToken': token,
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      print('FCM token saved for user: $userId');
      print('FCM token: $token');
    } catch (error) {
      print('FCM token save error: $error');
    }
  }
}