import 'package:cloud_firestore/cloud_firestore.dart';

class GroupModel {
  final String id;
  final String name;
  final String description;
  final String channelId;
  final String ownerId;
  final String? imageUrl;
  final String visibility; // 'public' or 'private'
  final bool memberMessagingEnabled;
  final int memberCount;
  final int messageCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  const GroupModel({
    required this.id,
    required this.name,
    required this.description,
    required this.channelId,
    required this.ownerId,
    this.imageUrl,
    this.visibility = 'public',
    this.memberMessagingEnabled = true,
    this.memberCount = 0,
    this.messageCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory GroupModel.fromMap(Map<String, dynamic> map, {String? id}) {
    return GroupModel(
      id: id ?? map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      description: map['description'] as String? ?? '',
      channelId: map['channelId'] as String? ?? '',
      ownerId: map['ownerId'] as String? ?? '',
      imageUrl: map['imageUrl'] as String?,
      visibility: map['visibility'] as String? ?? 'public',
      memberMessagingEnabled: map['memberMessagingEnabled'] as bool? ?? true,
      memberCount: (map['memberCount'] as num?)?.toInt() ?? 0,
      messageCount: (map['messageCount'] as num?)?.toInt() ?? 0,
      createdAt: _toDateTime(map['createdAt']),
      updatedAt: _toDateTime(map['updatedAt']),
    );
  }

  factory GroupModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return GroupModel.fromMap(data, id: doc.id);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'channelId': channelId,
      'ownerId': ownerId,
      'imageUrl': imageUrl,
      'visibility': visibility,
      'memberMessagingEnabled': memberMessagingEnabled,
      'memberCount': memberCount,
      'messageCount': messageCount,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  Map<String, dynamic> toCreateMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'channelId': channelId,
      'ownerId': ownerId,
      'imageUrl': imageUrl,
      'visibility': visibility,
      'memberMessagingEnabled': memberMessagingEnabled,
      'memberCount': memberCount,
      'messageCount': messageCount,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  GroupModel copyWith({
    String? id,
    String? name,
    String? description,
    String? channelId,
    String? ownerId,
    String? imageUrl,
    String? visibility,
    bool? memberMessagingEnabled,
    int? memberCount,
    int? messageCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return GroupModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      channelId: channelId ?? this.channelId,
      ownerId: ownerId ?? this.ownerId,
      imageUrl: imageUrl ?? this.imageUrl,
      visibility: visibility ?? this.visibility,
      memberMessagingEnabled: memberMessagingEnabled ?? this.memberMessagingEnabled,
      memberCount: memberCount ?? this.memberCount,
      messageCount: messageCount ?? this.messageCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static DateTime _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.now();
  }
}
