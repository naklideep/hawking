import 'package:cloud_firestore/cloud_firestore.dart';

class ConversationModel {
  final String id;
  final List<String> participantIds;
  final Map<String, String> participantNames;
  final Map<String, String?> participantPhotos;
  final String? lastMessage;
  final DateTime? lastMessageAt;
  final Map<String, int> unreadCounts;
  final DateTime createdAt;

  const ConversationModel({
    required this.id,
    required this.participantIds,
    required this.participantNames,
    required this.participantPhotos,
    this.lastMessage,
    this.lastMessageAt,
    this.unreadCounts = const {},
    required this.createdAt,
  });

  factory ConversationModel.fromMap(Map<String, dynamic> map, {String? id}) {
    final rawNames = map['participantNames'] as Map<String, dynamic>? ?? {};
    final rawPhotos = map['participantPhotos'] as Map<String, dynamic>? ?? {};
    final rawUnread = map['unreadCounts'] as Map<String, dynamic>? ?? {};

    return ConversationModel(
      id: id ?? map['id'] as String? ?? '',
      participantIds: List<String>.from(map['participantIds'] ?? const []),
      participantNames: rawNames.map((k, v) => MapEntry(k, v?.toString() ?? '')),
      participantPhotos: rawPhotos.map((k, v) => MapEntry(k, v as String?)),
      lastMessage: map['lastMessage'] as String?,
      lastMessageAt: map['lastMessageAt'] != null ? _toDateTime(map['lastMessageAt']) : null,
      unreadCounts: rawUnread.map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0)),
      createdAt: _toDateTime(map['createdAt']),
    );
  }

  factory ConversationModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return ConversationModel.fromMap(data, id: doc.id);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'participantIds': participantIds,
      'participantNames': participantNames,
      'participantPhotos': participantPhotos,
      'lastMessage': lastMessage,
      'lastMessageAt': lastMessageAt != null ? Timestamp.fromDate(lastMessageAt!) : null,
      'unreadCounts': unreadCounts,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  Map<String, dynamic> toCreateMap() {
    return {
      'id': id,
      'participantIds': participantIds,
      'participantNames': participantNames,
      'participantPhotos': participantPhotos,
      'lastMessage': lastMessage,
      'lastMessageAt': null,
      'unreadCounts': unreadCounts,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  ConversationModel copyWith({
    String? id,
    List<String>? participantIds,
    Map<String, String>? participantNames,
    Map<String, String?>? participantPhotos,
    String? lastMessage,
    DateTime? lastMessageAt,
    Map<String, int>? unreadCounts,
    DateTime? createdAt,
  }) {
    return ConversationModel(
      id: id ?? this.id,
      participantIds: participantIds ?? this.participantIds,
      participantNames: participantNames ?? this.participantNames,
      participantPhotos: participantPhotos ?? this.participantPhotos,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      unreadCounts: unreadCounts ?? this.unreadCounts,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  static DateTime _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.now();
  }
}
