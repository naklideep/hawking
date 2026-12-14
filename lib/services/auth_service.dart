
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

  Future<UserModel> registerWithEmailAndPassword({
    required String email,
    required String password,
    required String displayName,
    required String username,
    required String requestedRole,
  }) async {
    // 1. Check if username is already taken.
    final usernameQuery = await _firestore
        .collection(AppConstants.usersCollection)
        .where(
      'username',
      isEqualTo: username.toLowerCase().trim(),
    )
        .limit(1)
        .get();

    if (usernameQuery.docs.isNotEmpty) {
      throw 'Username is already taken. Please choose another.';
    }

    // 2. Create Firebase Auth user.
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final uid = cred.user!.uid;

    // Default role assignment logic.
    final assignedRole =
    (requestedRole == AppConstants.rolePublisher)
        ? AppConstants.rolePublisher
        : AppConstants.roleSubscriber;

    final initialStatus =
    (assignedRole == AppConstants.rolePublisher)
        ? AppConstants.statusActive
        : AppConstants.statusActive;

    final userModel = UserModel(
      uid: uid,
      displayName: displayName.trim(),
      username: username.toLowerCase().trim(),
      email: email.trim(),
      role: assignedRole,
      accountStatus: initialStatus,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    // 3. Write private user profile.
    await _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .set(userModel.toCreateMap());

    // 4. Create public member profile.
    await _syncPublicProfile(userModel);

    await cred.user!.updateDisplayName(displayName.trim());

    return userModel;
  }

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
      throw 'Your account has been suspended. Please contact support.';
    }

    return profile;
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(
      email: email.trim(),
    );
  }

  Future<void> updateProfile({
    required String displayName,
    File? newProfileImage,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw 'Not authenticated';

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

    // Sync updated information to public profile.
    final updatedProfile = await getUserProfile(user.uid);

    if (updatedProfile != null) {
      await _syncPublicProfile(updatedProfile);
    }
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }
}
