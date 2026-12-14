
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

  // Prevent duplicate notification initialization.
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

  // ============================================================
  // AUTH STATE INITIALIZATION
  // ============================================================

  void _init() {
    debugPrint('[AUTH PROVIDER] Listening to Firebase auth state...');

    _authStateSub = _authService.authStateChanges.listen(
          (User? user) {
        debugPrint(
          '[AUTH STATE] Firebase auth changed: '
              '${user == null ? "SIGNED OUT" : "SIGNED IN"}',
        );

        // Cancel the previous profile listener.
        _userSub?.cancel();
        _userSub = null;

        if (user != null) {
          debugPrint('[AUTH STATE] Fetching user profile...');

          _userSub = _authService.streamUserProfile(user.uid).listen(
                (profile) {
              if (_disposed) return;

              debugPrint(
                '[PROFILE STREAM] Profile received: '
                    '${profile == null ? "NULL" : "AVAILABLE"}',
              );

              _userModel = profile;
              _setLoading(false);

              if (profile != null) {
                debugPrint(
                  '[PROFILE STREAM] Profile loaded successfully',
                );

                _initializeNotifications(profile.uid);
              } else {
                debugPrint(
                  '[PROFILE STREAM] WARNING: User profile is null',
                );
              }
            },
            onError: (error, stackTrace) {
              if (_disposed) return;

              debugPrint('[PROFILE STREAM] ERROR: $error');
              debugPrint('[PROFILE STREAM] STACK: $stackTrace');

              _errorMessage =
              'Unable to load user profile: $error';

              _setLoading(false);
            },
          );
        } else {
          debugPrint('[AUTH STATE] User signed out');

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

  // ============================================================
  // NOTIFICATION INITIALIZATION
  // ============================================================

  Future<void> _initializeNotifications(String uid) async {
    // Avoid initializing notifications repeatedly for the same user.
    if (_notificationsInitializedForUid == uid) {
      debugPrint(
        '[NOTIFICATIONS] Already initialized for this user. Skipping.',
      );
      return;
    }

    // Set before awaiting to prevent simultaneous duplicate calls.
    _notificationsInitializedForUid = uid;

    try {
      debugPrint('[NOTIFICATIONS] Initializing notifications...');

      await _notificationService.initialize(uid);

      debugPrint('[NOTIFICATIONS] Initialization completed');
    } catch (e, stackTrace) {
      // Allow retry if initialization fails.
      if (_notificationsInitializedForUid == uid) {
        _notificationsInitializedForUid = null;
      }

      debugPrint('[NOTIFICATIONS] ERROR: $e');
      debugPrint('[NOTIFICATIONS] STACK: $stackTrace');
    }
  }

  // ============================================================
  // LOGIN
  // ============================================================

  Future<bool> login(String email, String password) async {
    debugPrint('\n========== AUTH PROVIDER LOGIN ==========');
    debugPrint('[LOGIN] Login method called');
    debugPrint('[LOGIN] Email: $email');
    debugPrint('[LOGIN] Password length: ${password.length}');

    try {
      _errorMessage = null;
      _setLoading(true);

      debugPrint('[LOGIN] Calling AuthService.signIn...');

      await _authService.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      debugPrint('[LOGIN] Firebase sign-in completed');
      debugPrint(
        '[LOGIN] Current Firebase user exists: '
            '${FirebaseAuth.instance.currentUser != null}',
      );

      _setLoading(false);

      debugPrint('[LOGIN] SUCCESS');
      debugPrint('========== LOGIN END ==========\n');

      return true;
    } on FirebaseAuthException catch (e, stackTrace) {
      debugPrint('[LOGIN] FIREBASE AUTH ERROR');
      debugPrint('[LOGIN] Code: ${e.code}');
      debugPrint('[LOGIN] Message: ${e.message}');
      debugPrint('[LOGIN] Stack: $stackTrace');

      _errorMessage = _getFirebaseErrorMessage(e.code);
      _setLoading(false);

      debugPrint('[LOGIN] User-friendly error: $_errorMessage');
      debugPrint('========== LOGIN END ==========\n');

      return false;
    } catch (e, stackTrace) {
      debugPrint('[LOGIN] UNKNOWN ERROR: $e');
      debugPrint('[LOGIN] STACK TRACE: $stackTrace');

      _errorMessage = 'Login failed: $e';
      _setLoading(false);

      debugPrint('========== LOGIN END ==========\n');

      return false;
    }
  }

  // ============================================================
  // FIREBASE ERROR MESSAGES
  // ============================================================

  String _getFirebaseErrorMessage(String code) {
    debugPrint('[AUTH ERROR HANDLER] Processing code: $code');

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

  // ============================================================
  // REGISTER
  // ============================================================

  Future<bool> register({
    required String email,
    required String password,
    required String displayName,
    required String username,
    required String requestedRole,
  }) async {
    debugPrint('\n========== REGISTER DEBUG ==========');
    debugPrint('[REGISTER] Starting registration...');
    debugPrint('[REGISTER] Email: $email');
    debugPrint('[REGISTER] Username: $username');
    debugPrint('[REGISTER] Requested role: $requestedRole');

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

      debugPrint('[REGISTER] Registration completed');

      _setLoading(false);

      return true;
    } on FirebaseAuthException catch (e, stackTrace) {
      debugPrint('[REGISTER] Firebase error: ${e.code}');
      debugPrint('[REGISTER] Message: ${e.message}');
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

  // ============================================================
  // RESET PASSWORD
  // ============================================================

  Future<bool> resetPassword(String email) async {
    debugPrint('[RESET PASSWORD] Requested for: $email');

    try {
      _errorMessage = null;
      _setLoading(true);

      await _authService.sendPasswordResetEmail(email);

      debugPrint('[RESET PASSWORD] Email sent successfully');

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

  // ============================================================
  // UPDATE PROFILE
  // ============================================================

  Future<bool> updateProfile({
    required String displayName,
    File? newProfileImage,
  }) async {
    debugPrint('[PROFILE UPDATE] Starting...');
    debugPrint('[PROFILE UPDATE] Display name: $displayName');
    debugPrint(
      '[PROFILE UPDATE] New image: ${newProfileImage != null}',
    );

    try {
      _errorMessage = null;
      _setLoading(true);

      await _authService.updateProfile(
        displayName: displayName,
        newProfileImage: newProfileImage,
      );

      debugPrint('[PROFILE UPDATE] Completed successfully');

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

  // ============================================================
  // LOGOUT
  // ============================================================

  Future<void> logout() async {
    debugPrint('[LOGOUT] Logging out...');

    try {
      await _authService.signOut();

      debugPrint('[LOGOUT] Firebase sign-out completed');
    } catch (e, stackTrace) {
      debugPrint('[LOGOUT] ERROR: $e');
      debugPrint('[LOGOUT] STACK: $stackTrace');

      rethrow;
    }
  }

  // ============================================================
  // LOADING STATE
  // ============================================================

  void _setLoading(bool value) {
    _isLoading = value;

    if (!_disposed) {
      notifyListeners();
    }
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    debugPrint('[AUTH PROVIDER] Disposing...');

    _disposed = true;

    _authStateSub?.cancel();
    _userSub?.cancel();

    super.dispose();
  }
}
