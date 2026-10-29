import 'package:cloud_firestore/cloud_firestore.dart';

class MessageModel {
  final String id;
  final String senderId;
  final String senderName;
  final String? senderPhotoUrl;
  final String content;
  final String type; // 'text', 'image', 'file', 'system'
  final DateTime createdAt;
  final DateTime? editedAt;
  final bool isEdited;
  final bool isPinned;
  final bool isDeleted;
  final String? replyToMessageId;
  final String? imageUrl;
  final String? fileName;
  final Map<String, dynamic>? metadata;

  const MessageModel({
    required this.id,
    required this.senderId,
    required this.senderName,
    this.senderPhotoUrl,
    required this.content,
    this.type = 'text',
    required this.createdAt,
    this.editedAt,
    this.isEdited = false,
    this.isPinned = false,
    this.isDeleted = false,
    this.replyToMessageId,
    this.imageUrl,
    this.fileName,
    this.metadata,
  });

  factory MessageModel.fromMap(Map<String, dynamic> map, {String? id}) {
    return MessageModel(
      id: id ?? map['id'] as String? ?? '',
      senderId: map['senderId'] as String? ?? '',
      senderName: map['senderName'] as String? ?? '',
      senderPhotoUrl: map['senderPhotoUrl'] as String?,
      content: map['content'] as String? ?? '',
      type: map['type'] as String? ?? 'text',
      createdAt: _toDateTime(map['createdAt']),
      editedAt: map['editedAt'] != null ? _toDateTime(map['editedAt']) : null,
      isEdited: map['isEdited'] as bool? ?? false,
      isPinned: map['isPinned'] as bool? ?? false,
      isDeleted: map['isDeleted'] as bool? ?? false,
      replyToMessageId: map['replyToMessageId'] as String?,
      imageUrl: map['imageUrl'] as String?,
      fileName: map['fileName'] as String?,
      metadata: map['metadata'] as Map<String, dynamic>?,
    );
  }

  factory MessageModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return MessageModel.fromMap(data, id: doc.id);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'senderId': senderId,
      'senderName': senderName,
      'senderPhotoUrl': senderPhotoUrl,
      'content': content,
      'type': type,
      'createdAt': Timestamp.fromDate(createdAt),
      'editedAt': editedAt != null ? Timestamp.fromDate(editedAt!) : null,
      'isEdited': isEdited,
      'isPinned': isPinned,
      'isDeleted': isDeleted,
      'replyToMessageId': replyToMessageId,
      'imageUrl': imageUrl,
      'fileName': fileName,
      'metadata': metadata,
    };
  }

  Map<String, dynamic> toCreateMap() {
    return {
      'id': id,
      'senderId': senderId,
      'senderName': senderName,
      'senderPhotoUrl': senderPhotoUrl,
      'content': content,
      'type': type,
      'createdAt': FieldValue.serverTimestamp(),
      'editedAt': null,
      'isEdited': isEdited,
      'isPinned': isPinned,
      'isDeleted': isDeleted,
      'replyToMessageId': replyToMessageId,
      'imageUrl': imageUrl,
      'fileName': fileName,
      'metadata': metadata,
    };
  }

  MessageModel copyWith({
    String? id,
    String? senderId,
    String? senderName,
    String? senderPhotoUrl,
    String? content,
    String? type,
    DateTime? createdAt,
    DateTime? editedAt,
    bool? isEdited,
    bool? isPinned,
    bool? isDeleted,
    String? replyToMessageId,
    String? imageUrl,
    String? fileName,
    Map<String, dynamic>? metadata,
  }) {
    return MessageModel(
      id: id ?? this.id,
      senderId: senderId ?? this.senderId,
      senderName: senderName ?? this.senderName,
      senderPhotoUrl: senderPhotoUrl ?? this.senderPhotoUrl,
      content: content ?? this.content,
      type: type ?? this.type,
      createdAt: createdAt ?? this.createdAt,
      editedAt: editedAt ?? this.editedAt,
      isEdited: isEdited ?? this.isEdited,
      isPinned: isPinned ?? this.isPinned,
      isDeleted: isDeleted ?? this.isDeleted,
      replyToMessageId: replyToMessageId ?? this.replyToMessageId,
      imageUrl: imageUrl ?? this.imageUrl,
      fileName: fileName ?? this.fileName,
      metadata: metadata ?? this.metadata,
    );
  }

  static DateTime _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.now();
  }
}
