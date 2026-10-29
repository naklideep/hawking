import 'package:cloud_firestore/cloud_firestore.dart';

class ReportModel {
  final String id;
  final String reporterId;
  final String reporterName;
  final String targetType; // 'message', 'user', 'channel', 'group'
  final String targetId;
  final String? messageContent;
  final String? reason;
  final String? description;
  final String status; // 'pending', 'reviewed', 'resolved', 'dismissed'
  final DateTime createdAt;
  final String? reviewedBy;
  final DateTime? reviewedAt;

  const ReportModel({
    required this.id,
    required this.reporterId,
    required this.reporterName,
    required this.targetType,
    required this.targetId,
    this.messageContent,
    this.reason,
    this.description,
    this.status = 'pending',
    required this.createdAt,
    this.reviewedBy,
    this.reviewedAt,
  });

  factory ReportModel.fromMap(Map<String, dynamic> map, {String? id}) {
    return ReportModel(
      id: id ?? map['id'] as String? ?? '',
      reporterId: map['reporterId'] as String? ?? '',
      reporterName: map['reporterName'] as String? ?? '',
      targetType: map['targetType'] as String? ?? 'message',
      targetId: map['targetId'] as String? ?? '',
      messageContent: map['messageContent'] as String?,
      reason: map['reason'] as String?,
      description: map['description'] as String?,
      status: map['status'] as String? ?? 'pending',
      createdAt: _toDateTime(map['createdAt']),
      reviewedBy: map['reviewedBy'] as String?,
      reviewedAt: map['reviewedAt'] != null ? _toDateTime(map['reviewedAt']) : null,
    );
  }

  factory ReportModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return ReportModel.fromMap(data, id: doc.id);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'reporterId': reporterId,
      'reporterName': reporterName,
      'targetType': targetType,
      'targetId': targetId,
      'messageContent': messageContent,
      'reason': reason,
      'description': description,
      'status': status,
      'createdAt': Timestamp.fromDate(createdAt),
      'reviewedBy': reviewedBy,
      'reviewedAt': reviewedAt != null ? Timestamp.fromDate(reviewedAt!) : null,
    };
  }

  Map<String, dynamic> toCreateMap() {
    return {
      'id': id,
      'reporterId': reporterId,
      'reporterName': reporterName,
      'targetType': targetType,
      'targetId': targetId,
      'messageContent': messageContent,
      'reason': reason,
      'description': description,
      'status': status,
      'createdAt': FieldValue.serverTimestamp(),
      'reviewedBy': null,
      'reviewedAt': null,
    };
  }

  ReportModel copyWith({
    String? id,
    String? reporterId,
    String? reporterName,
    String? targetType,
    String? targetId,
    String? messageContent,
    String? reason,
    String? description,
    String? status,
    DateTime? createdAt,
    String? reviewedBy,
    DateTime? reviewedAt,
  }) {
    return ReportModel(
      id: id ?? this.id,
      reporterId: reporterId ?? this.reporterId,
      reporterName: reporterName ?? this.reporterName,
      targetType: targetType ?? this.targetType,
      targetId: targetId ?? this.targetId,
      messageContent: messageContent ?? this.messageContent,
      reason: reason ?? this.reason,
      description: description ?? this.description,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      reviewedAt: reviewedAt ?? this.reviewedAt,
    );
  }

  static DateTime _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.now();
  }
}
