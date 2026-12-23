
import 'package:cloud_firestore/cloud_firestore.dart';

class JoinRequestModel {
  final String id;
  final String userId;
  final String userName;
  final String userEmail;
  final String? userPhotoUrl;
  final String targetType;
  final String targetId;
  final String targetName;
  final String ownerId;
  final String direction;
  final String? message;
  final String status;
  final String? reviewedBy;
  final String? rejectionReason;
  final DateTime createdAt;
  final DateTime? reviewedAt;

  const JoinRequestModel({
    required this.id,
    required this.userId,
    required this.userName,
    required this.userEmail,
    this.userPhotoUrl,
    required this.targetType,
    required this.targetId,
    required this.targetName,
    this.ownerId = '',
    this.direction = 'invite',
    this.message,
    this.status = 'pending',
    this.reviewedBy,
    this.rejectionReason,
    required this.createdAt,
    this.reviewedAt,
  });

  bool get isInvite => direction == 'invite';

  bool get isRideRequest => direction == 'request';

  factory JoinRequestModel.fromMap(
      Map<String, dynamic> map, {
        String? id,
      }) {
    return JoinRequestModel(
      id: id ?? map['id'] as String? ?? '',
      userId: map['userId'] as String? ?? '',
      userName: map['userName'] as String? ?? '',
      userEmail: map['userEmail'] as String? ?? '',
      userPhotoUrl: map['userPhotoUrl'] as String?,
      targetType: map['targetType'] as String? ?? 'channel',
      targetId: map['targetId'] as String? ?? '',
      targetName: map['targetName'] as String? ?? '',
      ownerId: map['ownerId'] as String? ?? '',
      direction: map['direction'] as String? ?? 'invite',
      message: map['message'] as String?,
      status: map['status'] as String? ?? 'pending',
      reviewedBy: map['reviewedBy'] as String?,
      rejectionReason: map['rejectionReason'] as String?,
      createdAt: _toDateTime(map['createdAt']),
      reviewedAt: map['reviewedAt'] != null
          ? _toDateTime(map['reviewedAt'])
          : null,
    );
  }

  factory JoinRequestModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};

    return JoinRequestModel.fromMap(data, id: doc.id);
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'userName': userName,
    'userEmail': userEmail,
    'userPhotoUrl': userPhotoUrl,
    'targetType': targetType,
    'targetId': targetId,
    'targetName': targetName,
    'ownerId': ownerId,
    'direction': direction,
    'message': message,
    'status': status,
    'reviewedBy': reviewedBy,
    'rejectionReason': rejectionReason,
    'createdAt': Timestamp.fromDate(createdAt),
    'reviewedAt': reviewedAt != null
        ? Timestamp.fromDate(reviewedAt!)
        : null,
  };

  Map<String, dynamic> toCreateMap() => {
    'id': id,
    'userId': userId,
    'userName': userName,
    'userEmail': userEmail,
    'userPhotoUrl': userPhotoUrl,
    'targetType': targetType,
    'targetId': targetId,
    'targetName': targetName,
    'ownerId': ownerId,
    'direction': direction,
    'message': message,
    'status': status,
    'reviewedBy': reviewedBy,
    'rejectionReason': rejectionReason,
    'createdAt': FieldValue.serverTimestamp(),
    'reviewedAt': null,
  };

  static DateTime _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.now();
  }
}
