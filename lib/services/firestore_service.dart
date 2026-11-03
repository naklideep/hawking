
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

  // ============================================================
  // CHANNELS
  // ============================================================

  Stream<List<ChannelModel>> streamPublicChannels() {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .where(
      'visibility',
      isEqualTo: AppConstants.visibilityPublic,
    )
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
          .map((doc) => ChannelModel.fromFirestore(doc))
          .toList(),
    );
  }

  Stream<List<ChannelModel>> streamPublisherChannels(
      String ownerId,
      ) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .where('ownerId', isEqualTo: ownerId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
          .map((doc) => ChannelModel.fromFirestore(doc))
          .toList(),
    );
  }

  Stream<ChannelModel?> streamChannel(String channelId) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .snapshots()
        .map(
          (doc) => doc.exists
          ? ChannelModel.fromFirestore(doc)
          : null,
    );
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
    final cleanName = name.trim();
    final cleanDescription = description.trim();

    if (cleanName.isEmpty) {
      throw ArgumentError('Channel name cannot be empty.');
    }

    if (ownerId.trim().isEmpty) {
      throw ArgumentError('Owner ID cannot be empty.');
    }

    final channelRef =
    _firestore.collection(AppConstants.channelsCollection).doc();

    String? imageUrl;
    String? uploadedPath;

    try {
      // Upload cover image if provided.
      if (imageFile != null) {
        uploadedPath = 'channels/${channelRef.id}/cover.jpg';

        final storageRef = _storage.ref().child(uploadedPath);

        await storageRef.putFile(
          imageFile,
          SettableMetadata(contentType: 'image/jpeg'),
        );

        imageUrl = await storageRef.getDownloadURL();
      }

      final channel = ChannelModel(
        id: channelRef.id,
        name: cleanName,
        description: cleanDescription,
        ownerId: ownerId,
        ownerName: ownerName,
        imageUrl: imageUrl,
        visibility: visibility,
        subscriberMessagingEnabled:
        subscriberMessagingEnabled,
        subscriberInvitationsEnabled:
        subscriberInvitationsEnabled,
        memberCount: 1,
        messageCount: 0,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final memberRef = channelRef
          .collection(AppConstants.membersSubcollection)
          .doc(ownerId);

      final ownerMember = MemberModel(
        userId: ownerId,
        displayName: ownerName,
        role: 'admin',
        status: AppConstants.memberActive,
        joinedAt: DateTime.now(),
      );

      final batch = _firestore.batch();

      final channelData = channel.toCreateMap()
        ..['createdAt'] = FieldValue.serverTimestamp()
        ..['updatedAt'] = FieldValue.serverTimestamp();

      final memberData = ownerMember.toCreateMap()
        ..['joinedAt'] = FieldValue.serverTimestamp();

      batch.set(channelRef, channelData);
      batch.set(memberRef, memberData);

      await batch.commit();

      return channelRef.id;
    } catch (e) {
      // Remove uploaded cover if channel creation failed.
      if (uploadedPath != null) {
        try {
          await _storage.ref().child(uploadedPath).delete();
        } catch (_) {
          // Ignore cleanup failure.
        }
      }

      rethrow;
    }
  }

  Future<void> updateChannel(
      String channelId,
      Map<String, dynamic> data,
      ) async {
    final updates = Map<String, dynamic>.from(data)
      ..remove('id')
      ..remove('ownerId')
      ..remove('memberCount')
      ..remove('messageCount')
      ..['updatedAt'] = FieldValue.serverTimestamp();

    await _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .update(updates);
  }

  Future<void> deleteChannel(String channelId) async {
    // WARNING:
    // Firestore document deletion does not delete subcollections.
    // Use a trusted Cloud Function for recursive deletion.
    await _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .delete();
  }

  // ============================================================
  // CHANNEL MEMBERSHIP
  // ============================================================

  Stream<bool> isChannelMember(
      String channelId,
      String userId,
      ) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .collection(AppConstants.membersSubcollection)
        .doc(userId)
        .snapshots()
        .map(
          (doc) =>
      doc.exists &&
          doc.data()?['status'] == AppConstants.memberActive,
    );
  }

  Stream<List<MemberModel>> streamChannelMembers(
      String channelId,
      ) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .collection(AppConstants.membersSubcollection)
        .where(
      'status',
      isEqualTo: AppConstants.memberActive,
    )
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
          .map((doc) => MemberModel.fromFirestore(doc))
          .toList(),
    );
  }

  Future<void> joinChannel({
    required String channelId,
    required UserModel user,
  }) async {
    final channelRef =
    _firestore.collection(AppConstants.channelsCollection).doc(channelId);

    final memberRef = channelRef
        .collection(AppConstants.membersSubcollection)
        .doc(user.uid);

    await _firestore.runTransaction((transaction) async {
      // Read all documents before writing.
      final channelSnapshot = await transaction.get(channelRef);
      final memberSnapshot = await transaction.get(memberRef);

      if (!channelSnapshot.exists) {
        throw Exception('Channel not found.');
      }

      // Prevent duplicate membership/count increments.
      if (memberSnapshot.exists) {
        return;
      }

      final member = MemberModel(
        userId: user.uid,
        displayName: user.displayName,
        photoURL: user.photoURL,
        role: 'member',
        status: AppConstants.memberActive,
        joinedAt: DateTime.now(),
      );

      final memberData = member.toCreateMap()
        ..['joinedAt'] = FieldValue.serverTimestamp();

      transaction.set(memberRef, memberData);

      transaction.update(channelRef, {
        'memberCount': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> leaveChannel({
    required String channelId,
    required String userId,
  }) async {
    final channelRef =
    _firestore.collection(AppConstants.channelsCollection).doc(channelId);

    final memberRef = channelRef
        .collection(AppConstants.membersSubcollection)
        .doc(userId);

    await _firestore.runTransaction((transaction) async {
      final channelSnapshot = await transaction.get(channelRef);
      final memberSnapshot = await transaction.get(memberRef);

      if (!channelSnapshot.exists || !memberSnapshot.exists) {
        return;
      }

      transaction.delete(memberRef);

      transaction.update(channelRef, {
        'memberCount': FieldValue.increment(-1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> removeChannelMember({
    required String channelId,
    required String userId,
  }) async {
    await leaveChannel(
      channelId: channelId,
      userId: userId,
    );
  }

  // ============================================================
  // GROUPS
  // ============================================================

  Stream<List<GroupModel>> streamChannelGroups(
      String channelId,
      ) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .where('channelId', isEqualTo: channelId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
          .map((doc) => GroupModel.fromFirestore(doc))
          .toList(),
    );
  }

  Stream<GroupModel?> streamGroup(String groupId) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .snapshots()
        .map(
          (doc) => doc.exists
          ? GroupModel.fromFirestore(doc)
          : null,
    );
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
    final cleanName = name.trim();

    if (cleanName.isEmpty) {
      throw ArgumentError('Group name cannot be empty.');
    }

    final channelRef =
    _firestore.collection(AppConstants.channelsCollection).doc(channelId);

    final channelSnapshot = await channelRef.get();

    if (!channelSnapshot.exists) {
      throw Exception('Parent channel not found.');
    }

    final groupRef =
    _firestore.collection(AppConstants.groupsCollection).doc();

    final group = GroupModel(
      id: groupRef.id,
      name: cleanName,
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

    final memberRef = groupRef
        .collection(AppConstants.membersSubcollection)
        .doc(ownerId);

    final ownerMember = MemberModel(
      userId: ownerId,
      displayName: ownerName,
      role: 'admin',
      status: AppConstants.memberActive,
      joinedAt: DateTime.now(),
    );

    final groupData = group.toCreateMap()
      ..['createdAt'] = FieldValue.serverTimestamp()
      ..['updatedAt'] = FieldValue.serverTimestamp();

    final memberData = ownerMember.toCreateMap()
      ..['joinedAt'] = FieldValue.serverTimestamp();

    final batch = _firestore.batch();

    batch.set(groupRef, groupData);
    batch.set(memberRef, memberData);

    await batch.commit();

    return groupRef.id;
  }

  Future<void> updateGroup(
      String groupId,
      Map<String, dynamic> data,
      ) async {
    final updates = Map<String, dynamic>.from(data)
      ..remove('id')
      ..remove('ownerId')
      ..remove('channelId')
      ..remove('memberCount')
      ..remove('messageCount')
      ..['updatedAt'] = FieldValue.serverTimestamp();

    await _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .update(updates);
  }

  Future<void> deleteGroup(String groupId) async {
    // Group member subcollections are not automatically deleted.
    await _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .delete();
  }

  // ============================================================
  // GROUP MEMBERSHIP
  // ============================================================

  Stream<bool> isGroupMember(
      String groupId,
      String userId,
      ) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .collection(AppConstants.membersSubcollection)
        .doc(userId)
        .snapshots()
        .map(
          (doc) =>
      doc.exists &&
          doc.data()?['status'] == AppConstants.memberActive,
    );
  }

  Stream<List<MemberModel>> streamGroupMembers(
      String groupId,
      ) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .collection(AppConstants.membersSubcollection)
        .where(
      'status',
      isEqualTo: AppConstants.memberActive,
    )
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
          .map((doc) => MemberModel.fromFirestore(doc))
          .toList(),
    );
  }

  Future<void> joinGroup({
    required String groupId,
    required UserModel user,
  }) async {
    final groupRef =
    _firestore.collection(AppConstants.groupsCollection).doc(groupId);

    final memberRef = groupRef
        .collection(AppConstants.membersSubcollection)
        .doc(user.uid);

    await _firestore.runTransaction((transaction) async {
      final groupSnapshot = await transaction.get(groupRef);
      final memberSnapshot = await transaction.get(memberRef);

      if (!groupSnapshot.exists) {
        throw Exception('Group not found.');
      }

      if (memberSnapshot.exists) {
        return;
      }

      final member = MemberModel(
        userId: user.uid,
        displayName: user.displayName,
        photoURL: user.photoURL,
        role: 'member',
        status: AppConstants.memberActive,
        joinedAt: DateTime.now(),
      );

      final memberData = member.toCreateMap()
        ..['joinedAt'] = FieldValue.serverTimestamp();

      transaction.set(memberRef, memberData);

      transaction.update(groupRef, {
        'memberCount': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> leaveGroup({
    required String groupId,
    required String userId,
  }) async {
    final groupRef =
    _firestore.collection(AppConstants.groupsCollection).doc(groupId);

    final memberRef = groupRef
        .collection(AppConstants.membersSubcollection)
        .doc(userId);

    await _firestore.runTransaction((transaction) async {
      final groupSnapshot = await transaction.get(groupRef);
      final memberSnapshot = await transaction.get(memberRef);

      if (!groupSnapshot.exists || !memberSnapshot.exists) {
        return;
      }

      transaction.delete(memberRef);

      transaction.update(groupRef, {
        'memberCount': FieldValue.increment(-1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> removeGroupMember({
    required String groupId,
    required String userId,
  }) async {
    await leaveGroup(
      groupId: groupId,
      userId: userId,
    );
  }

  // ============================================================
  // USER SEARCH
  // ============================================================

  Future<List<UserModel>> searchUsers(String query) async {
    final clean = query.trim().toLowerCase();

    if (clean.isEmpty) {
      return [];
    }

    final snapshot = await _firestore
        .collection(AppConstants.usersCollection)
        .where(
      'username',
      isGreaterThanOrEqualTo: clean,
    )
        .where(
      'username',
      isLessThanOrEqualTo: '$clean\uf8ff',
    )
        .limit(20)
        .get();

    return snapshot.docs
        .map((doc) => UserModel.fromFirestore(doc))
        .toList();
  }
}
