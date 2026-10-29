import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../config/constants.dart';
import '../models/channel_model.dart';
import '../models/group_model.dart';
import '../models/member_model.dart';
import '../models/user_model.dart';

class FirestoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  // ──────────────── CHANNELS ────────────────

  Stream<List<ChannelModel>> streamPublicChannels() {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .where('visibility', isEqualTo: AppConstants.visibilityPublic)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs.map((d) => ChannelModel.fromFirestore(d)).toList());
  }

  Stream<List<ChannelModel>> streamPublisherChannels(String ownerId) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .where('ownerId', isEqualTo: ownerId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs.map((d) => ChannelModel.fromFirestore(d)).toList());
  }

  Stream<ChannelModel?> streamChannel(String channelId) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .snapshots()
        .map((doc) => doc.exists ? ChannelModel.fromFirestore(doc) : null);
  }

  Future<String> createChannel({
    required String name,
    required String description,
    required String ownerId,
    required String ownerName,
    String visibility = AppConstants.visibilityPublic,
    bool subscriberMessagingEnabled = true,
    bool subscriberInvitationsEnabled = false,
    File? imageFile,
  }) async {
    final docRef = _firestore.collection(AppConstants.channelsCollection).doc();

    String? imageUrl;
    if (imageFile != null) {
      final storageRef = _storage.ref().child('channels/${docRef.id}/cover.jpg');
      await storageRef.putFile(imageFile);
      imageUrl = await storageRef.getDownloadURL();
    }

    final channel = ChannelModel(
      id: docRef.id,
      name: name.trim(),
      description: description.trim(),
      ownerId: ownerId,
      ownerName: ownerName,
      imageUrl: imageUrl,
      visibility: visibility,
      subscriberMessagingEnabled: subscriberMessagingEnabled,
      subscriberInvitationsEnabled: subscriberInvitationsEnabled,
      memberCount: 1, // Owner is first member
      messageCount: 0,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final batch = _firestore.batch();
    batch.set(docRef, channel.toCreateMap());

    // Add owner as active admin member
    final memberRef = docRef.collection(AppConstants.membersSubcollection).doc(ownerId);
    final ownerMember = MemberModel(
      userId: ownerId,
      displayName: ownerName,
      role: 'admin',
      status: AppConstants.memberActive,
      joinedAt: DateTime.now(),
    );
    batch.set(memberRef, ownerMember.toCreateMap());

    await batch.commit();
    return docRef.id;
  }

  Future<void> updateChannel(String channelId, Map<String, dynamic> data) async {
    data['updatedAt'] = FieldValue.serverTimestamp();
    await _firestore.collection(AppConstants.channelsCollection).doc(channelId).update(data);
  }

  Future<void> deleteChannel(String channelId) async {
    await _firestore.collection(AppConstants.channelsCollection).doc(channelId).delete();
  }

  // ──────────────── CHANNEL MEMBERSHIP ────────────────

  Stream<bool> isChannelMember(String channelId, String userId) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .collection(AppConstants.membersSubcollection)
        .doc(userId)
        .snapshots()
        .map((doc) => doc.exists && doc.data()?['status'] == AppConstants.memberActive);
  }

  Stream<List<MemberModel>> streamChannelMembers(String channelId) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .collection(AppConstants.membersSubcollection)
        .where('status', isEqualTo: AppConstants.memberActive)
        .snapshots()
        .map((snap) => snap.docs.map((d) => MemberModel.fromFirestore(d)).toList());
  }

  Future<void> joinChannel({
    required String channelId,
    required UserModel user,
  }) async {
    final channelRef = _firestore.collection(AppConstants.channelsCollection).doc(channelId);
    final memberRef = channelRef.collection(AppConstants.membersSubcollection).doc(user.uid);

    final member = MemberModel(
      userId: user.uid,
      displayName: user.displayName,
      photoURL: user.photoURL,
      role: 'member',
      status: AppConstants.memberActive,
      joinedAt: DateTime.now(),
    );

    final batch = _firestore.batch();
    batch.set(memberRef, member.toCreateMap());
    batch.update(channelRef, {'memberCount': FieldValue.increment(1)});
    await batch.commit();
  }

  Future<void> leaveChannel({
    required String channelId,
    required String userId,
  }) async {
    final channelRef = _firestore.collection(AppConstants.channelsCollection).doc(channelId);
    final memberRef = channelRef.collection(AppConstants.membersSubcollection).doc(userId);

    final batch = _firestore.batch();
    batch.delete(memberRef);
    batch.update(channelRef, {'memberCount': FieldValue.increment(-1)});
    await batch.commit();
  }

  Future<void> removeChannelMember({
    required String channelId,
    required String userId,
  }) async {
    final channelRef = _firestore.collection(AppConstants.channelsCollection).doc(channelId);
    final memberRef = channelRef.collection(AppConstants.membersSubcollection).doc(userId);

    final batch = _firestore.batch();
    batch.delete(memberRef);
    batch.update(channelRef, {'memberCount': FieldValue.increment(-1)});
    await batch.commit();
  }

  // ──────────────── GROUPS ────────────────

  Stream<List<GroupModel>> streamChannelGroups(String channelId) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .where('channelId', isEqualTo: channelId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs.map((d) => GroupModel.fromFirestore(d)).toList());
  }

  Stream<GroupModel?> streamGroup(String groupId) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .snapshots()
        .map((doc) => doc.exists ? GroupModel.fromFirestore(doc) : null);
  }

  Future<String> createGroup({
    required String name,
    required String description,
    required String channelId,
    required String ownerId,
    required String ownerName,
    String visibility = AppConstants.visibilityPublic,
    bool memberMessagingEnabled = true,
  }) async {
    final docRef = _firestore.collection(AppConstants.groupsCollection).doc();

    final group = GroupModel(
      id: docRef.id,
      name: name.trim(),
      description: description.trim(),
      channelId: channelId,
      ownerId: ownerId,
      visibility: visibility,
      memberMessagingEnabled: memberMessagingEnabled,
      memberCount: 1,
      messageCount: 0,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final batch = _firestore.batch();
    batch.set(docRef, group.toCreateMap());

    final memberRef = docRef.collection(AppConstants.membersSubcollection).doc(ownerId);
    final ownerMember = MemberModel(
      userId: ownerId,
      displayName: ownerName,
      role: 'admin',
      status: AppConstants.memberActive,
      joinedAt: DateTime.now(),
    );
    batch.set(memberRef, ownerMember.toCreateMap());

    await batch.commit();
    return docRef.id;
  }

  Future<void> updateGroup(String groupId, Map<String, dynamic> data) async {
    data['updatedAt'] = FieldValue.serverTimestamp();
    await _firestore.collection(AppConstants.groupsCollection).doc(groupId).update(data);
  }

  Future<void> deleteGroup(String groupId) async {
    await _firestore.collection(AppConstants.groupsCollection).doc(groupId).delete();
  }

  // ──────────────── GROUP MEMBERSHIP ────────────────

  Stream<bool> isGroupMember(String groupId, String userId) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .collection(AppConstants.membersSubcollection)
        .doc(userId)
        .snapshots()
        .map((doc) => doc.exists && doc.data()?['status'] == AppConstants.memberActive);
  }

  Stream<List<MemberModel>> streamGroupMembers(String groupId) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .collection(AppConstants.membersSubcollection)
        .where('status', isEqualTo: AppConstants.memberActive)
        .snapshots()
        .map((snap) => snap.docs.map((d) => MemberModel.fromFirestore(d)).toList());
  }

  Future<void> joinGroup({
    required String groupId,
    required UserModel user,
  }) async {
    final groupRef = _firestore.collection(AppConstants.groupsCollection).doc(groupId);
    final memberRef = groupRef.collection(AppConstants.membersSubcollection).doc(user.uid);

    final member = MemberModel(
      userId: user.uid,
      displayName: user.displayName,
      photoURL: user.photoURL,
      role: 'member',
      status: AppConstants.memberActive,
      joinedAt: DateTime.now(),
    );

    final batch = _firestore.batch();
    batch.set(memberRef, member.toCreateMap());
    batch.update(groupRef, {'memberCount': FieldValue.increment(1)});
    await batch.commit();
  }

  Future<void> leaveGroup({
    required String groupId,
    required String userId,
  }) async {
    final groupRef = _firestore.collection(AppConstants.groupsCollection).doc(groupId);
    final memberRef = groupRef.collection(AppConstants.membersSubcollection).doc(userId);

    final batch = _firestore.batch();
    batch.delete(memberRef);
    batch.update(groupRef, {'memberCount': FieldValue.increment(-1)});
    await batch.commit();
  }

  Future<void> removeGroupMember({
    required String groupId,
    required String userId,
  }) async {
    final groupRef = _firestore.collection(AppConstants.groupsCollection).doc(groupId);
    final memberRef = groupRef.collection(AppConstants.membersSubcollection).doc(userId);

    final batch = _firestore.batch();
    batch.delete(memberRef);
    batch.update(groupRef, {'memberCount': FieldValue.increment(-1)});
    await batch.commit();
  }

  // ──────────────── SUBSCRIBER MANAGEMENT & SEARCH ────────────────

  Future<List<UserModel>> searchUsers(String query) async {
    if (query.trim().isEmpty) return [];
    final clean = query.trim().toLowerCase();

    // Query by username prefix
    final snap = await _firestore
        .collection(AppConstants.usersCollection)
        .where('username', isGreaterThanOrEqualTo: clean)
        .where('username', isLessThanOrEqualTo: '$clean\uf8ff')
        .limit(20)
        .get();

    return snap.docs.map((d) => UserModel.fromFirestore(d)).toList();
  }
}
