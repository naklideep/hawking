import 'package:cloud_firestore/cloud_firestore.dart';

class ChannelModel {
  final String id;
  final String name;
  final String description;
  final String ownerId;
  final String ownerName;
  final String? imageUrl;
  final String visibility; // 'public' or 'private'
  final bool subscriberMessagingEnabled;
  final bool subscriberInvitationsEnabled;
  final int memberCount;
  final int messageCount;
  final List<String> pinnedMessageIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ChannelModel({
    required this.id,
    required this.name,
    required this.description,
    required this.ownerId,
    required this.ownerName,
    this.imageUrl,
    this.visibility = 'public',
    this.subscriberMessagingEnabled = true,
    this.subscriberInvitationsEnabled = false,
    this.memberCount = 0,
    this.messageCount = 0,
    this.pinnedMessageIds = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  factory ChannelModel.fromMap(Map<String, dynamic> map, {String? id}) {
    return ChannelModel(
      id: id ?? map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      description: map['description'] as String? ?? '',
      ownerId: map['ownerId'] as String? ?? '',
      ownerName: map['ownerName'] as String? ?? '',
      imageUrl: map['imageUrl'] as String?,
      visibility: map['visibility'] as String? ?? 'public',
      subscriberMessagingEnabled: map['subscriberMessagingEnabled'] as bool? ?? true,
      subscriberInvitationsEnabled: map['subscriberInvitationsEnabled'] as bool? ?? false,
      memberCount: (map['memberCount'] as num?)?.toInt() ?? 0,
      messageCount: (map['messageCount'] as num?)?.toInt() ?? 0,
      pinnedMessageIds: List<String>.from(map['pinnedMessageIds'] ?? const []),
      createdAt: _toDateTime(map['createdAt']),
      updatedAt: _toDateTime(map['updatedAt']),
    );
  }

  factory ChannelModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return ChannelModel.fromMap(data, id: doc.id);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'ownerId': ownerId,
      'ownerName': ownerName,
      'imageUrl': imageUrl,
      'visibility': visibility,
      'subscriberMessagingEnabled': subscriberMessagingEnabled,
      'subscriberInvitationsEnabled': subscriberInvitationsEnabled,
      'memberCount': memberCount,
      'messageCount': messageCount,
      'pinnedMessageIds': pinnedMessageIds,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  Map<String, dynamic> toCreateMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'ownerId': ownerId,
      'ownerName': ownerName,
      'imageUrl': imageUrl,
      'visibility': visibility,
      'subscriberMessagingEnabled': subscriberMessagingEnabled,
      'subscriberInvitationsEnabled': subscriberInvitationsEnabled,
      'memberCount': memberCount,
      'messageCount': messageCount,
      'pinnedMessageIds': pinnedMessageIds,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  ChannelModel copyWith({
    String? id,
    String? name,
    String? description,
    String? ownerId,
    String? ownerName,
    String? imageUrl,
    String? visibility,
    bool? subscriberMessagingEnabled,
    bool? subscriberInvitationsEnabled,
    int? memberCount,
    int? messageCount,
    List<String>? pinnedMessageIds,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ChannelModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      ownerId: ownerId ?? this.ownerId,
      ownerName: ownerName ?? this.ownerName,
      imageUrl: imageUrl ?? this.imageUrl,
      visibility: visibility ?? this.visibility,
      subscriberMessagingEnabled: subscriberMessagingEnabled ?? this.subscriberMessagingEnabled,
      subscriberInvitationsEnabled: subscriberInvitationsEnabled ?? this.subscriberInvitationsEnabled,
      memberCount: memberCount ?? this.memberCount,
      messageCount: messageCount ?? this.messageCount,
      pinnedMessageIds: pinnedMessageIds ?? this.pinnedMessageIds,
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
