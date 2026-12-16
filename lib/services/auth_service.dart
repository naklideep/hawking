
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../config/constants.dart';
import '../models/user_model.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  User? get currentUser => _auth.currentUser;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // ------------------------------------------------------------
  // PUBLIC PROFILE SYNC
  // Called only when creating or updating a profile.
  // ------------------------------------------------------------

  Future<void> _syncPublicProfile(UserModel profile) async {
    final data = <String, dynamic>{
      'displayName': profile.displayName,
      'displayNameLower': profile.displayName.toLowerCase().trim(),
      'username': profile.username.toLowerCase().trim(),
    };

    if (profile.photoURL != null && profile.photoURL!.isNotEmpty) {
      data['photoURL'] = profile.photoURL;
    }

    await _firestore
        .collection('publicProfiles')
        .doc(profile.uid)
        .set(data);
  }

  // ------------------------------------------------------------
  // GET CURRENT USER PROFILE
  // Read-only.
  // ------------------------------------------------------------

  Future<UserModel?> getCurrentUserProfile() async {
    final user = _auth.currentUser;

    if (user == null) return null;

    return getUserProfile(user.uid);
  }

  // ------------------------------------------------------------
  // STREAM USER PROFILE
  // Read-only. Does not write to publicProfiles.
  // ------------------------------------------------------------

  Stream<UserModel?> streamUserProfile(String uid) {
    return _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .snapshots()
        .map((doc) {
      if (!doc.exists) return null;

      return UserModel.fromFirestore(doc);
    });
  }

  // ------------------------------------------------------------
  // GET USER PROFILE
  // Read-only. Does not write to publicProfiles.
  // ------------------------------------------------------------

  Future<UserModel?> getUserProfile(String uid) async {
    final doc = await _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .get();

    if (!doc.exists) return null;

    return UserModel.fromFirestore(doc);
  }

  // ------------------------------------------------------------
  // REGISTER
  // ------------------------------------------------------------

  Future<UserModel> registerWithEmailAndPassword({
    required String email,
    required String password,
    required String displayName,
    required String username,
    required String requestedRole,
  }) async {
    final normalizedUsername = username.toLowerCase().trim();
    final normalizedDisplayName = displayName.trim();

    if (normalizedUsername.isEmpty) {
      throw Exception('Username cannot be empty.');
    }

    if (normalizedDisplayName.isEmpty) {
      throw Exception('Display name cannot be empty.');
    }

    UserCredential? credential;

    try {
      // 1. Create Firebase Authentication account.
      credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      final user = credential.user;

      if (user == null) {
        throw Exception('Unable to create authentication account.');
      }

      final uid = user.uid;

      // 2. Prepare Firestore references.
      final usernameRef = _firestore
          .collection('usernames')
          .doc(normalizedUsername);

      final userRef = _firestore
          .collection(AppConstants.usersCollection)
          .doc(uid);

      final publicProfileRef = _firestore
          .collection('publicProfiles')
          .doc(uid);

      // 3. Assign safe default role.
      // Never trust requestedRole for privileged role assignment.
      final assignedRole = AppConstants.roleSubscriber;
      final initialStatus = AppConstants.statusActive;

      final userModel = UserModel(
        uid: uid,
        displayName: normalizedDisplayName,
        username: normalizedUsername,
        email: email.trim(),
        role: assignedRole,
        accountStatus: initialStatus,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // 4. Atomically reserve username and create profiles.
      await _firestore.runTransaction((transaction) async {
        final usernameSnapshot = await transaction.get(usernameRef);

        if (usernameSnapshot.exists) {
          throw Exception(
            'Username is already taken. Please choose another.',
          );
        }

        transaction.set(usernameRef, {
          'uid': uid,
        });

        transaction.set(
          userRef,
          userModel.toCreateMap(),
        );

        transaction.set(publicProfileRef, {
          'displayName': userModel.displayName,
          'displayNameLower':
          userModel.displayName.toLowerCase().trim(),
          'username': userModel.username,
        });
      });

      // 5. Update Firebase Auth display name.
      await user.updateDisplayName(normalizedDisplayName);

      return userModel;
    } catch (e) {
      // Roll back newly created Auth account if registration fails.
      if (credential?.user != null) {
        try {
          await credential!.user!.delete();
        } catch (deleteError) {
          // Keep this error in logs for recovery.
          print('Auth rollback failed: $deleteError');
        }
      }

      rethrow;
    }
  }

  // ------------------------------------------------------------
  // LOGIN
  // Authenticate first, then fetch profile.
  // ------------------------------------------------------------

  Future<UserModel?> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final user = credential.user;

    if (user == null) {
      throw Exception('Firebase did not return a user account.');
    }

    // Fetch profile without writing to publicProfiles.
    final profile = await getUserProfile(user.uid);

    if (profile == null) {
      throw Exception(
        'Your account exists, but your user profile could not be found. '
            'Please contact support.',
      );
    }

    if (profile.accountStatus == AppConstants.statusSuspended) {
      await _auth.signOut();

      throw Exception(
        'Your account has been suspended. Please contact support.',
      );
    }

    return profile;
  }

  // ------------------------------------------------------------
  // RESET PASSWORD
  // ------------------------------------------------------------

  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(
      email: email.trim(),
    );
  }

  // ------------------------------------------------------------
  // UPDATE PROFILE
  // ------------------------------------------------------------

  Future<void> updateProfile({
    required String displayName,
    File? newProfileImage,
  }) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw Exception('Not authenticated.');
    }

    final normalizedDisplayName = displayName.trim();

    if (normalizedDisplayName.isEmpty) {
      throw Exception('Display name cannot be empty.');
    }

    String? photoUrl;

    if (newProfileImage != null) {
      final ref = _storage
          .ref()
          .child('profiles/${user.uid}/avatar.jpg');

      await ref.putFile(newProfileImage);

      photoUrl = await ref.getDownloadURL();

      await user.updatePhotoURL(photoUrl);
    }

    await user.updateDisplayName(normalizedDisplayName);

    final updateData = <String, dynamic>{
      'displayName': normalizedDisplayName,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (photoUrl != null) {
      updateData['photoURL'] = photoUrl;
    }

    await _firestore
        .collection(AppConstants.usersCollection)
        .doc(user.uid)
        .update(updateData);

    // Fetch updated profile (read-only).
    final updatedProfile = await getUserProfile(user.uid);

    // Sync public profile only after an actual profile update.
    if (updatedProfile != null) {
      await _syncPublicProfile(updatedProfile);
    }
  }

  // ------------------------------------------------------------
  // LOGOUT
  // ------------------------------------------------------------

  Future<void> signOut() async {
    await _auth.signOut();
  }
}
