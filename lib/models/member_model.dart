import 'package:cloud_firestore/cloud_firestore.dart';

class MemberModel {
  final String userId;
  final String displayName;
  final String? photoURL;
  final String role; // 'admin' or 'member'
  final String status; // 'active', 'pending', 'removed', 'banned'
  final DateTime joinedAt;
  final String? addedBy;

  const MemberModel({
    required this.userId,
    required this.displayName,
    this.photoURL,
    this.role = 'member',
    this.status = 'active',
    required this.joinedAt,
    this.addedBy,
  });

  factory MemberModel.fromMap(Map<String, dynamic> map, {String? userId}) {
    return MemberModel(
      userId: userId ?? map['userId'] as String? ?? '',
      displayName: map['displayName'] as String? ?? '',
      photoURL: map['photoURL'] as String?,
      role: map['role'] as String? ?? 'member',
      status: map['status'] as String? ?? 'active',
      joinedAt: _toDateTime(map['joinedAt']),
      addedBy: map['addedBy'] as String?,
    );
  }

  factory MemberModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return MemberModel.fromMap(data, userId: doc.id);
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'displayName': displayName,
      'photoURL': photoURL,
      'role': role,
      'status': status,
      'joinedAt': Timestamp.fromDate(joinedAt),
      'addedBy': addedBy,
    };
  }

  Map<String, dynamic> toCreateMap() {
    return {
      'userId': userId,
      'displayName': displayName,
      'photoURL': photoURL,
      'role': role,
      'status': status,
      'joinedAt': FieldValue.serverTimestamp(),
      'addedBy': addedBy,
    };
  }

  MemberModel copyWith({
    String? userId,
    String? displayName,
    String? photoURL,
    String? role,
    String? status,
    DateTime? joinedAt,
    String? addedBy,
  }) {
    return MemberModel(
      userId: userId ?? this.userId,
      displayName: displayName ?? this.displayName,
      photoURL: photoURL ?? this.photoURL,
      role: role ?? this.role,
      status: status ?? this.status,
      joinedAt: joinedAt ?? this.joinedAt,
      addedBy: addedBy ?? this.addedBy,
    );
  }

  static DateTime _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.now();
  }
}
