
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class NotificationsScreen extends StatelessWidget {
  final String uid;

  const NotificationsScreen({
    super.key,
    required this.uid,
  });

  CollectionReference<Map<String, dynamic>> get _notifications =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('notifications');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FF),
      appBar: AppBar(
        title: const Text('Notifications'),
        backgroundColor: const Color(0xFFF5F7FF),
        surfaceTintColor: Colors.transparent,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _notifications
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Could not load notifications.'),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final notifications = snapshot.data?.docs ?? [];

          if (notifications.isEmpty) {
            return _emptyState();
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: notifications.length,
            separatorBuilder: (_, __) =>
            const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final doc = notifications[index];
              final data = doc.data();

              final type = data['type']?.toString() ?? '';
              final title = type == 'ride_request_approved'
                  ? 'Ride request approved'
                  : type == 'ride_request_rejected'
                  ? 'Ride request rejected'
                  : type == 'ride_continued'
                  ? 'Return ride created'
                  : 'Notification';

              final message =
                  data['message']?.toString() ?? '';

              final isRead = data['read'] == true;
              final isApproved = type == 'ride_request_approved';
              final isContinued = type == 'ride_continued';

              return Material(
                color: isRead ? Colors.white : const Color(0xFFEEF0FF),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () async {
                    try {
                      if (!isRead) {
                        await doc.reference.update({
                          'read': true,
                        });
                      }

                      if (!context.mounted) return;

                      final rideId =
                      data['rideId']?.toString();

                      if (rideId != null && rideId.isNotEmpty) {
                        context.push('/ride/$rideId');
                      }
                    } catch (e) {
                      if (!context.mounted) return;

                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Could not open notification: $e',
                          ),
                        ),
                      );
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: isContinued
                                ? Colors.blue.withOpacity(0.12)
                                : isApproved
                                ? Colors.green.withOpacity(0.12)
                                : Colors.red.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            isContinued
                                ? Icons.repeat_rounded
                                : isApproved
                                ? Icons.check_circle_outline_rounded
                                : Icons.cancel_outlined,
                            color: isContinued
                                ? Colors.blue
                                : isApproved
                                ? Colors.green
                                : Colors.redAccent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF172044),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                message,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.blueGrey.shade600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _formatTime(data['createdAt']),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.blueGrey.shade400,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!isRead)
                          Container(
                            width: 9,
                            height: 9,
                            margin: const EdgeInsets.only(top: 5),
                            decoration: const BoxDecoration(
                              color: Color(0xFF5366D8),
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.notifications_none_rounded,
              size: 64,
              color: Colors.blueGrey.shade200,
            ),
            const SizedBox(height: 16),
            const Text(
              'No notifications yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF172044),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Ride updates will appear here.',
              style: TextStyle(
                color: Colors.blueGrey.shade500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(dynamic timestamp) {
    if (timestamp is! Timestamp) return 'Just now';

    final date = timestamp.toDate();
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inSeconds < 60) {
      return 'Just now';
    }

    if (difference.inMinutes < 60) {
      return '${difference.inMinutes} min ago';
    }

    if (difference.inHours < 24) {
      return '${difference.inHours} hr ago';
    }

    if (difference.inDays < 7) {
      return '${difference.inDays} days ago';
    }

    return '${date.day}/${date.month}/${date.year}';
  }
}
