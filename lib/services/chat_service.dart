import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../config/constants.dart';
import '../models/conversation_model.dart';
import '../models/message_model.dart';
import '../models/user_model.dart';
import '../utils/helpers.dart';

class ChatService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  // ──────────────── CHANNEL CHAT ────────────────

  Stream<List<MessageModel>> streamChannelMessages(String channelId, {int limit = 50}) {
    return _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .collection(AppConstants.messagesSubcollection)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => MessageModel.fromFirestore(d)).toList());
  }

  Future<void> sendChannelMessage({
    required String channelId,
    required UserModel sender,
    required String content,
    String type = AppConstants.messageText,
    File? imageFile,
  }) async {
    final msgRef = _firestore
        .collection(AppConstants.channelsCollection)
        .doc(channelId)
        .collection(AppConstants.messagesSubcollection)
        .doc();

    String? imageUrl;
    if (imageFile != null) {
      final storageRef = _storage.ref().child('channels/$channelId/messages/${msgRef.id}.jpg');
      await storageRef.putFile(imageFile);
      imageUrl = await storageRef.getDownloadURL();
    }

    final message = MessageModel(
      id: msgRef.id,
      senderId: sender.uid,
      senderName: sender.displayName,
      senderPhotoUrl: sender.photoURL,
      content: content.trim(),
      type: imageUrl != null ? AppConstants.messageImage : type,
      imageUrl: imageUrl,
      createdAt: DateTime.now(),
    );

    final batch = _firestore.batch();
    batch.set(msgRef, message.toCreateMap());
    batch.update(
      _firestore.collection(AppConstants.channelsCollection).doc(channelId),
      {'messageCount': FieldValue.increment(1)},
    );

    await batch.commit();
  }

  // ──────────────── GROUP CHAT ────────────────

  Stream<List<MessageModel>> streamGroupMessages(String groupId, {int limit = 50}) {
    return _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .collection(AppConstants.messagesSubcollection)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => MessageModel.fromFirestore(d)).toList());
  }

  Future<void> sendGroupMessage({
    required String groupId,
    required UserModel sender,
    required String content,
    String type = AppConstants.messageText,
    File? imageFile,
  }) async {
    final msgRef = _firestore
        .collection(AppConstants.groupsCollection)
        .doc(groupId)
        .collection(AppConstants.messagesSubcollection)
        .doc();

    String? imageUrl;
    if (imageFile != null) {
      final storageRef = _storage.ref().child('groups/$groupId/messages/${msgRef.id}.jpg');
      await storageRef.putFile(imageFile);
      imageUrl = await storageRef.getDownloadURL();
    }

    final message = MessageModel(
      id: msgRef.id,
      senderId: sender.uid,
      senderName: sender.displayName,
      senderPhotoUrl: sender.photoURL,
      content: content.trim(),
      type: imageUrl != null ? AppConstants.messageImage : type,
      imageUrl: imageUrl,
      createdAt: DateTime.now(),
    );

    final batch = _firestore.batch();
    batch.set(msgRef, message.toCreateMap());
    batch.update(
      _firestore.collection(AppConstants.groupsCollection).doc(groupId),
      {'messageCount': FieldValue.increment(1)},
    );

    await batch.commit();
  }

  // ──────────────── PRIVATE 1-ON-1 CONVERSATIONS ────────────────

  Stream<List<ConversationModel>> streamUserConversations(String userId) {
    return _firestore
        .collection(AppConstants.conversationsCollection)
        .where('participantIds', arrayContains: userId)
        .orderBy('lastMessageAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs.map((d) => ConversationModel.fromFirestore(d)).toList());
  }

  Stream<List<MessageModel>> streamConversationMessages(String conversationId, {int limit = 50}) {
    return _firestore
        .collection(AppConstants.conversationsCollection)
        .doc(conversationId)
        .collection(AppConstants.messagesSubcollection)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => MessageModel.fromFirestore(d)).toList());
  }

  Future<String> getOrCreateConversation({
    required UserModel currentUser,
    required UserModel otherUser,
  }) async {
    final convId = Helpers.generateConversationId(currentUser.uid, otherUser.uid);
    final convRef = _firestore.collection(AppConstants.conversationsCollection).doc(convId);

    final doc = await convRef.get();
    if (!doc.exists) {
      final conversation = ConversationModel(
        id: convId,
        participantIds: [currentUser.uid, otherUser.uid]..sort(),
        participantNames: {
          currentUser.uid: currentUser.displayName,
          otherUser.uid: otherUser.displayName,
        },
        participantPhotos: {
          currentUser.uid: currentUser.photoURL,
          otherUser.uid: otherUser.photoURL,
        },
        createdAt: DateTime.now(),
      );
      await convRef.set(conversation.toCreateMap());
    }
    return convId;
  }

  Future<void> sendPrivateMessage({
    required String conversationId,
    required UserModel sender,
    required UserModel recipient,
    required String content,
    File? imageFile,
  }) async {
    final msgRef = _firestore
        .collection(AppConstants.conversationsCollection)
        .doc(conversationId)
        .collection(AppConstants.messagesSubcollection)
        .doc();

    String? imageUrl;
    if (imageFile != null) {
      final storageRef = _storage.ref().child('conversations/$conversationId/messages/${msgRef.id}.jpg');
      await storageRef.putFile(imageFile);
      imageUrl = await storageRef.getDownloadURL();
    }

    final message = MessageModel(
      id: msgRef.id,
      senderId: sender.uid,
      senderName: sender.displayName,
      senderPhotoUrl: sender.photoURL,
      content: content.trim(),
      type: imageUrl != null ? AppConstants.messageImage : AppConstants.messageText,
      imageUrl: imageUrl,
      createdAt: DateTime.now(),
    );

    final convRef = _firestore.collection(AppConstants.conversationsCollection).doc(conversationId);

    final batch = _firestore.batch();
    batch.set(msgRef, message.toCreateMap());
    batch.update(convRef, {
      'lastMessage': content.trim(),
      'lastMessageAt': FieldValue.serverTimestamp(),
      'unreadCounts.${recipient.uid}': FieldValue.increment(1),
    });

    await batch.commit();
  }

  // ──────────────── MESSAGE ACTIONS (DELETE / PIN) ────────────────

  Future<void> deleteMessage({
    required String collectionPath, // 'channels/channelId' or 'groups/groupId'
    required String messageId,
  }) async {
    await _firestore
        .doc(collectionPath)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .update({
      'isDeleted': true,
      'content': 'This message was deleted',
      'editedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> togglePinMessage({
    required String channelId,
    required String messageId,
    required bool isCurrentlyPinned,
  }) async {
    final channelRef = _firestore.collection(AppConstants.channelsCollection).doc(channelId);
    final msgRef = channelRef.collection(AppConstants.messagesSubcollection).doc(messageId);

    final batch = _firestore.batch();
    batch.update(msgRef, {'isPinned': !isCurrentlyPinned});
    if (isCurrentlyPinned) {
      batch.update(channelRef, {
        'pinnedMessageIds': FieldValue.arrayRemove([messageId]),
      });
    } else {
      batch.update(channelRef, {
        'pinnedMessageIds': FieldValue.arrayUnion([messageId]),
      });
    }
    await batch.commit();
  }
}
