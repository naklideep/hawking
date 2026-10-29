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
        .map((doc) => doc.exists ? UserModel.fromFirestore(doc) : null);
  }

  Future<UserModel?> getUserProfile(String uid) async {
    final doc = await _firestore.collection(AppConstants.usersCollection).doc(uid).get();
    if (!doc.exists) return null;
    return UserModel.fromFirestore(doc);
  }

  Future<UserModel> registerWithEmailAndPassword({
    required String email,
    required String password,
    required String displayName,
    required String username,
    required String requestedRole,
  }) async {
    // 1. Check if username is already taken
    final usernameQuery = await _firestore
        .collection(AppConstants.usersCollection)
        .where('username', isEqualTo: username.toLowerCase().trim())
        .limit(1)
        .get();

    if (usernameQuery.docs.isNotEmpty) {
      throw 'Username is already taken. Please choose another.';
    }

    // 2. Create Firebase Auth user
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final uid = cred.user!.uid;

    // Default role assignment logic:
    // Publishers might require pending approval or automatic based on policy
    final assignedRole = (requestedRole == AppConstants.rolePublisher)
        ? AppConstants.rolePublisher
        : AppConstants.roleSubscriber;

    final initialStatus = (assignedRole == AppConstants.rolePublisher)
        ? AppConstants.statusActive // or pendingApproval if strictly enforced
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

    // 3. Write user profile to Firestore
    await _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .set(userModel.toCreateMap());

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
    if (profile != null && profile.accountStatus == AppConstants.statusSuspended) {
      await _auth.signOut();
      throw 'Your account has been suspended. Please contact support.';
    }
    return profile;
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> updateProfile({
    required String displayName,
    File? newProfileImage,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw 'Not authenticated';

    String? photoUrl;
    if (newProfileImage != null) {
      final ref = _storage.ref().child('profiles/${user.uid}/avatar.jpg');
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

    await _firestore.collection(AppConstants.usersCollection).doc(user.uid).update(updateData);
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }
}
