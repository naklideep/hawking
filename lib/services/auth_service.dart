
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

  // Sync safe profile information to publicProfiles.
  Future<void> _syncPublicProfile(UserModel profile) async {
    final data = <String, dynamic>{
      'displayName': profile.displayName,
      'username': profile.username,
    };

    if (profile.photoURL != null && profile.photoURL!.isNotEmpty) {
      data['photoURL'] = profile.photoURL;
    }

    await _firestore
        .collection('publicProfiles')
        .doc(profile.uid)
        .set(data);
  }

  Future<UserModel?> getCurrentUserProfile() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    return getUserProfile(user.uid);
  }

  Stream<UserModel?> streamUserProfile(String uid) {
    return _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .snapshots()
        .asyncMap((doc) async {
      if (!doc.exists) return null;

      final profile = UserModel.fromFirestore(doc);

      await _syncPublicProfile(profile);

      return profile;
    });
  }

  Future<UserModel?> getUserProfile(String uid) async {
    final doc = await _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .get();

    if (!doc.exists) return null;

    final profile = UserModel.fromFirestore(doc);

    await _syncPublicProfile(profile);

    return profile;
  }

  // REGISTER
  Future<UserModel> registerWithEmailAndPassword({
    required String email,
    required String password,
    required String displayName,
    required String username,
    required String requestedRole,
  }) async {
    final normalizedUsername = username.toLowerCase().trim();

    if (normalizedUsername.isEmpty) {
      throw Exception('Username cannot be empty.');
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

      // 3. Assign a safe default role.
      // Publisher privileges should be granted through trusted authorization.
      final assignedRole = AppConstants.roleSubscriber;

      final initialStatus = AppConstants.statusActive;

      final userModel = UserModel(
        uid: uid,
        displayName: displayName.trim(),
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

        final publicData = <String, dynamic>{
          'displayName': userModel.displayName,
          'username': userModel.username,
        };

        transaction.set(publicProfileRef, publicData);
      });

      // 5. Update Firebase Auth display name.
      await user.updateDisplayName(displayName.trim());

      return userModel;
    } catch (e) {
      // Roll back the newly created Auth account if registration fails.
      if (credential?.user != null) {
        try {
          await credential!.user!.delete();
        } catch (deleteError) {
          print('Auth rollback failed: $deleteError');
        }
      }

      rethrow;
    }
  }

  // LOGIN
  Future<UserModel?> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final profile = await getUserProfile(cred.user!.uid);

    if (profile != null &&
        profile.accountStatus == AppConstants.statusSuspended) {
      await _auth.signOut();
      throw Exception(
        'Your account has been suspended. Please contact support.',
      );
    }

    return profile;
  }

  // RESET PASSWORD
  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(
      email: email.trim(),
    );
  }

  // UPDATE PROFILE
  Future<void> updateProfile({
    required String displayName,
    File? newProfileImage,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Not authenticated');

    String? photoUrl;

    if (newProfileImage != null) {
      final ref = _storage
          .ref()
          .child('profiles/${user.uid}/avatar.jpg');

      await ref.putFile(newProfileImage);

      photoUrl = await ref.getDownloadURL();

      await user.updatePhotoURL(photoUrl);
    }

    await user.updateDisplayName(displayName.trim());

    final updateData = <String, dynamic>{
      'displayName': displayName.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (photoUrl != null) {
      updateData['photoURL'] = photoUrl;
    }

    await _firestore
        .collection(AppConstants.usersCollection)
        .doc(user.uid)
        .update(updateData);

    final updatedProfile = await getUserProfile(user.uid);

    if (updatedProfile != null) {
      await _syncPublicProfile(updatedProfile);
    }
  }

  // LOGOUT
  Future<void> signOut() async {
    await _auth.signOut();
  }
}
