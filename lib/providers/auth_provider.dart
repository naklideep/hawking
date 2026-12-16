
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';

class AuthProvider with ChangeNotifier {
  final AuthService _authService = AuthService();
  final NotificationService _notificationService =
  NotificationService();

  UserModel? _userModel;

  bool _isLoading = true;
  String? _errorMessage;

  StreamSubscription<User?>? _authStateSub;
  StreamSubscription<UserModel?>? _userSub;

  bool _disposed = false;
  String? _notificationsInitializedForUid;

  UserModel? get userModel => _userModel;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  bool get isAuthenticated => _userModel != null;
  bool get isPublisher => _userModel?.role == 'publisher';
  bool get isSubscriber => _userModel?.role == 'subscriber';
  bool get isAdmin => _userModel?.role == 'admin';

  AuthProvider() {
    debugPrint('[AUTH PROVIDER] Initializing...');
    _init();
  }

  // ------------------------------------------------------------
  // AUTH STATE INITIALIZATION
  // ------------------------------------------------------------

  void _init() {
    debugPrint('[AUTH PROVIDER] Listening to Firebase auth state...');

    _authStateSub = _authService.authStateChanges.listen(
          (User? user) {
        if (_disposed) return;

        debugPrint(
          '[AUTH STATE] ${user == null ? "SIGNED OUT" : "SIGNED IN"}',
        );

        _userSub?.cancel();
        _userSub = null;

        if (user != null) {
          debugPrint('[AUTH STATE] Loading profile...');

          _userSub = _authService
              .streamUserProfile(user.uid)
              .listen(
                (profile) {
              if (_disposed) return;

              debugPrint(
                '[PROFILE STREAM] '
                    '${profile == null ? "PROFILE MISSING" : "PROFILE AVAILABLE"}',
              );

              _userModel = profile;

              if (profile != null) {
                _errorMessage = null;
                _initializeNotifications(profile.uid);
              } else {
                _errorMessage =
                'Your account profile could not be found.';
              }

              _setLoading(false);
            },
            onError: (error, stackTrace) {
              if (_disposed) return;

              debugPrint('[PROFILE STREAM] ERROR: $error');
              debugPrint('[PROFILE STREAM] STACK: $stackTrace');

              _userModel = null;
              _errorMessage = _getProfileErrorMessage(error);

              _setLoading(false);
            },
          );
        } else {
          _userModel = null;
          _notificationsInitializedForUid = null;
          _errorMessage = null;

          _setLoading(false);
        }
      },
      onError: (error, stackTrace) {
        if (_disposed) return;

        debugPrint('[AUTH STATE] ERROR: $error');
        debugPrint('[AUTH STATE] STACK: $stackTrace');

        _errorMessage = 'Authentication state error: $error';
        _setLoading(false);
      },
    );
  }

  // ------------------------------------------------------------
  // NOTIFICATION INITIALIZATION
  // ------------------------------------------------------------

  Future<void> _initializeNotifications(String uid) async {
    if (_notificationsInitializedForUid == uid) {
      return;
    }

    _notificationsInitializedForUid = uid;

    try {
      debugPrint('[NOTIFICATIONS] Initializing for $uid...');

      await _notificationService.initialize(uid);

      debugPrint('[NOTIFICATIONS] Initialization completed');
    } catch (e, stackTrace) {
      if (_notificationsInitializedForUid == uid) {
        _notificationsInitializedForUid = null;
      }

      debugPrint('[NOTIFICATIONS] ERROR: $e');
      debugPrint('[NOTIFICATIONS] STACK: $stackTrace');
    }
  }

  // ------------------------------------------------------------
  // LOGIN
  // ------------------------------------------------------------

  Future<bool> login(String email, String password) async {
    debugPrint('[LOGIN] Login started');

    try {
      _errorMessage = null;
      _setLoading(true);

      final profile =
      await _authService.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (profile == null) {
        throw Exception('User profile could not be loaded.');
      }

      if (_disposed) return false;

      _userModel = profile;
      _errorMessage = null;

      // The auth-state listener also loads the live profile.
      _initializeNotifications(profile.uid);

      _setLoading(false);

      debugPrint('[LOGIN] Successful');
      return true;
    } on FirebaseAuthException catch (e, stackTrace) {
      debugPrint('[LOGIN] Firebase Auth error: ${e.code}');
      debugPrint('[LOGIN] Message: ${e.message}');
      debugPrint('[LOGIN] Stack: $stackTrace');

      _errorMessage = _getFirebaseErrorMessage(e.code);
      _setLoading(false);

      return false;
    } catch (e, stackTrace) {
      debugPrint('[LOGIN] ERROR: $e');
      debugPrint('[LOGIN] STACK: $stackTrace');

      _errorMessage = _getProfileErrorMessage(e);

      // A profile failure can happen after Firebase has signed in.
      // Sign out to avoid leaving a partially authenticated session.
      if (_authService.currentUser != null &&
          _userModel == null) {
        try {
          await _authService.signOut();
        } catch (signOutError) {
          debugPrint('[LOGIN] Sign-out after failure: $signOutError');
        }
      }

      _setLoading(false);
      return false;
    }
  }

  // ------------------------------------------------------------
  // ERROR MESSAGES
  // ------------------------------------------------------------

  String _getFirebaseErrorMessage(String code) {
    switch (code) {
      case 'invalid-email':
        return 'The email address is invalid.';

      case 'user-not-found':
        return 'No account exists with this email.';

      case 'wrong-password':
        return 'Incorrect password. Please try again.';

      case 'invalid-credential':
        return 'Invalid email or password.';

      case 'user-disabled':
        return 'This account has been disabled.';

      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';

      case 'network-request-failed':
        return 'Network error. Check your internet connection.';

      case 'operation-not-allowed':
        return 'Email/password login is not enabled in Firebase.';

      case 'email-already-in-use':
        return 'This email is already registered.';

      case 'weak-password':
        return 'Password is too weak.';

      case 'requires-recent-login':
        return 'Please login again before performing this action.';

      default:
        return 'Authentication failed ($code). Please try again.';
    }
  }

  String _getProfileErrorMessage(Object error) {
    final message = error.toString();

    if (message.contains('permission-denied')) {
      return 'You signed in, but access to your user profile was denied. '
          'Please check your account permissions.';
    }

    if (message.contains('unavailable') ||
        message.contains('network')) {
      return 'Unable to load your profile. Check your internet connection.';
    }

    if (message.contains('suspended')) {
      return 'Your account has been suspended. Please contact support.';
    }

    if (message.contains('could not be found')) {
      return message.replaceFirst('Exception: ', '');
    }

    return 'Unable to load your account profile. Please try again.';
  }

  // ------------------------------------------------------------
  // REGISTER
  // ------------------------------------------------------------

  Future<bool> register({
    required String email,
    required String password,
    required String displayName,
    required String username,
    required String requestedRole,
  }) async {
    try {
      _errorMessage = null;
      _setLoading(true);

      await _authService.registerWithEmailAndPassword(
        email: email,
        password: password,
        displayName: displayName,
        username: username,
        requestedRole: requestedRole,
      );

      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e, stackTrace) {
      debugPrint('[REGISTER] Firebase error: ${e.code}');
      debugPrint('[REGISTER] Stack: $stackTrace');

      _errorMessage = _getFirebaseErrorMessage(e.code);
      _setLoading(false);

      return false;
    } catch (e, stackTrace) {
      debugPrint('[REGISTER] ERROR: $e');
      debugPrint('[REGISTER] STACK: $stackTrace');

      _errorMessage = 'Registration failed: $e';
      _setLoading(false);

      return false;
    }
  }

  // ------------------------------------------------------------
  // RESET PASSWORD
  // ------------------------------------------------------------

  Future<bool> resetPassword(String email) async {
    try {
      _errorMessage = null;
      _setLoading(true);

      await _authService.sendPasswordResetEmail(email);

      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e, stackTrace) {
      debugPrint('[RESET PASSWORD] Firebase error: ${e.code}');
      debugPrint('[RESET PASSWORD] Stack: $stackTrace');

      _errorMessage = _getFirebaseErrorMessage(e.code);
      _setLoading(false);

      return false;
    } catch (e, stackTrace) {
      debugPrint('[RESET PASSWORD] ERROR: $e');
      debugPrint('[RESET PASSWORD] STACK: $stackTrace');

      _errorMessage = 'Password reset failed: $e';
      _setLoading(false);

      return false;
    }
  }

  // ------------------------------------------------------------
  // UPDATE PROFILE
  // ------------------------------------------------------------

  Future<bool> updateProfile({
    required String displayName,
    File? newProfileImage,
  }) async {
    try {
      _errorMessage = null;
      _setLoading(true);

      await _authService.updateProfile(
        displayName: displayName,
        newProfileImage: newProfileImage,
      );

      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e, stackTrace) {
      debugPrint('[PROFILE UPDATE] Firebase error: ${e.code}');
      debugPrint('[PROFILE UPDATE] Stack: $stackTrace');

      _errorMessage = _getFirebaseErrorMessage(e.code);
      _setLoading(false);

      return false;
    } catch (e, stackTrace) {
      debugPrint('[PROFILE UPDATE] ERROR: $e');
      debugPrint('[PROFILE UPDATE] STACK: $stackTrace');

      _errorMessage = 'Profile update failed: $e';
      _setLoading(false);

      return false;
    }
  }

  // ------------------------------------------------------------
  // LOGOUT
  // ------------------------------------------------------------

  Future<void> logout() async {
    debugPrint('[LOGOUT] Logging out...');

    await _authService.signOut();

    _userModel = null;
    _notificationsInitializedForUid = null;
    _errorMessage = null;

    _setLoading(false);
  }

  // ------------------------------------------------------------
  // LOADING STATE
  // ------------------------------------------------------------

  void _setLoading(bool value) {
    _isLoading = value;

    if (!_disposed) {
      notifyListeners();
    }
  }

  // ------------------------------------------------------------
  // DISPOSE
  // ------------------------------------------------------------

  @override
  void dispose() {
    debugPrint('[AUTH PROVIDER] Disposing...');

    _disposed = true;

    _authStateSub?.cancel();
    _userSub?.cancel();

    super.dispose();
  }
}
