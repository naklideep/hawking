import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';

class AuthProvider with ChangeNotifier {
  final AuthService _authService = AuthService();
  final NotificationService _notificationService = NotificationService();

  UserModel? _userModel;
  bool _isLoading = true;
  String? _errorMessage;
  StreamSubscription<UserModel?>? _userSub;

  UserModel? get userModel => _userModel;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  bool get isAuthenticated => _userModel != null;
  bool get isPublisher => _userModel?.role == 'publisher';
  bool get isSubscriber => _userModel?.role == 'subscriber';
  bool get isAdmin => _userModel?.role == 'admin';

  AuthProvider() {
    _init();
  }

  void _init() {
    _authService.authStateChanges.listen((User? user) {
      _userSub?.cancel();
      if (user != null) {
        _userSub = _authService.streamUserProfile(user.uid).listen((profile) {
          _userModel = profile;
          _isLoading = false;
          notifyListeners();

          if (profile != null) {
            _notificationService.initialize(profile.uid);
          }
        });
      } else {
        _userModel = null;
        _isLoading = false;
        notifyListeners();
      }
    });
  }

  Future<bool> login(String email, String password) async {
    try {
      _setLoading(true);
      _errorMessage = null;
      await _authService.signInWithEmailAndPassword(email: email, password: password);
      _setLoading(false);
      return true;
    } catch (e) {
      _setLoading(false);
      _errorMessage = e.toString();
      return false;
    }
  }

  Future<bool> register({
    required String email,
    required String password,
    required String displayName,
    required String username,
    required String requestedRole,
  }) async {
    try {
      _setLoading(true);
      _errorMessage = null;
      await _authService.registerWithEmailAndPassword(
        email: email,
        password: password,
        displayName: displayName,
        username: username,
        requestedRole: requestedRole,
      );
      _setLoading(false);
      return true;
    } catch (e) {
      _setLoading(false);
      _errorMessage = e.toString();
      return false;
    }
  }

  Future<bool> resetPassword(String email) async {
    try {
      _setLoading(true);
      _errorMessage = null;
      await _authService.sendPasswordResetEmail(email);
      _setLoading(false);
      return true;
    } catch (e) {
      _setLoading(false);
      _errorMessage = e.toString();
      return false;
    }
  }

  Future<bool> updateProfile({
    required String displayName,
    File? newProfileImage,
  }) async {
    try {
      _setLoading(true);
      _errorMessage = null;
      await _authService.updateProfile(
        displayName: displayName,
        newProfileImage: newProfileImage,
      );
      _setLoading(false);
      return true;
    } catch (e) {
      _setLoading(false);
      _errorMessage = e.toString();
      return false;
    }
  }

  Future<void> logout() async {
    await _authService.signOut();
  }

  void _setLoading(bool val) {
    _isLoading = val;
    notifyListeners();
  }

  @override
  void dispose() {
    _userSub?.cancel();
    super.dispose();
  }
}
