import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/join_request_model.dart';
import '../../services/ride_service.dart';

const _bg = Color(0xFFF5F7FF);
const _primary = Color(0xFF5366D8);
const _ink = Color(0xFF172044);
const _tint = Color(0xFFEEF0FF);

class NotificationsScreen extends StatefulWidget {
  final String uid;

  const NotificationsScreen({
    super.key,
    required this.uid,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final CollectionReference<Map<String, dynamic>> _notifications =
  FirebaseFirestore.instance
      .collection('users')
      .doc(widget.uid)
      .collection('notifications');

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream =
  _notifications.orderBy('createdAt', descending: true).snapshots();

  Future<void> _markAllRead(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> unread,
      ) async {
    final messenger = ScaffoldMessenger.of(context);

    try {
      // A Firestore batch is limited in size, so write in chunks.
      for (var i = 0; i < unread.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        for (final doc in unread.skip(i).take(400)) {
          batch.update(doc.reference, {'read': true});
        }
        await batch.commit();
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not mark as read: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];
        final unread = docs.where((d) => d.data()['read'] != true).toList();

        return Scaffold(
          backgroundColor: _bg,
          appBar: AppBar(
            title: const Text('Notifications'),
            backgroundColor: _bg,
            surfaceTintColor: Colors.transparent,
            actions: [
              if (unread.isNotEmpty)
                TextButton(
                  onPressed: () => _markAllRead(unread),
                  child: const Text('Mark all read'),
                ),
              const SizedBox(width: 8),
            ],
          ),
          body: _buildBody(snapshot, docs),
        );
      },
    );
  }

  Widget _buildBody(
      AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot,
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) {
    if (snapshot.hasError) {
      return const Center(child: Text('Could not load notifications.'));
    }

    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }

    if (docs.isEmpty) return const _EmptyState();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) => _NotificationCard(
            key: ValueKey(docs[index].id),
            doc: docs[index],
            uid: widget.uid,
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Card ─────────────────────────

class _NotificationCard extends StatelessWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  final String uid;

  const _NotificationCard({
    super.key,
    required this.doc,
    required this.uid,
  });

  ({String title, IconData icon, Color color}) _style(String type) {
    switch (type) {
      case 'ride_join_request':
        return (
        title: 'New join request',
        icon: Icons.person_add_alt_1_rounded,
        color: Colors.orange,
        );
      case 'ride_request_approved':
        return (
        title: 'Ride request approved',
        icon: Icons.check_circle_outline_rounded,
        color: Colors.green,
        );
      case 'ride_request_rejected':
        return (
        title: 'Ride request rejected',
        icon: Icons.cancel_outlined,
        color: Colors.redAccent,
        );
      case 'ride_continued':
        return (
        title: 'Return ride created',
        icon: Icons.repeat_rounded,
        color: Colors.blue,
        );
      default:
        return (
        title: 'Notification',
        icon: Icons.notifications_none_rounded,
        color: _primary,
        );
    }
  }

  Future<void> _open(BuildContext context) async {
    final data = doc.data();

    try {
      if (data['read'] != true) {
        await doc.reference.update({'read': true});
      }

      if (!context.mounted) return;

      final rideId = data['rideId']?.toString();

      if (rideId != null && rideId.isNotEmpty) {
        context.push('/ride/$rideId');
      }
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open notification: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = doc.data();
    final type = data['type']?.toString() ?? '';
    final style = _style(type);
    final isRead = data['read'] == true;

    return Material(
      color: isRead ? Colors.white : _tint,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _open(context),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: style.color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(style.icon, color: style.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      style.title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      data['message']?.toString() ?? '',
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
                    if (type == 'ride_join_request')
                      _JoinRequestActions(notification: doc, driverId: uid),
                  ],
                ),
              ),
              if (!isRead)
                Container(
                  width: 9,
                  height: 9,
                  margin: const EdgeInsets.only(top: 5, left: 8),
                  decoration: const BoxDecoration(
                    color: _primary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(dynamic timestamp) {
    if (timestamp is! Timestamp) return 'Just now';

    final date = timestamp.toDate();
    final difference = DateTime.now().difference(date);

    if (difference.inSeconds < 60) return 'Just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes} min ago';
    if (difference.inHours < 24) return '${difference.inHours} hr ago';
    if (difference.inDays == 1) return '1 day ago';
    if (difference.inDays < 7) return '${difference.inDays} days ago';

    return '${date.day}/${date.month}/${date.year}';
  }
}

// ───────────────────────── Accept / Reject ─────────────────────────

class _JoinRequestActions extends StatefulWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> notification;
  final String driverId;

  const _JoinRequestActions({
    required this.notification,
    required this.driverId,
  });

  @override
  State<_JoinRequestActions> createState() => _JoinRequestActionsState();
}

class _JoinRequestActionsState extends State<_JoinRequestActions> {
  final _service = RideService();
  bool _busy = false;

  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _requestStream =
  _service.joinRequests
      .doc(widget.notification.data()['requestId']?.toString())
      .snapshots();

  Future<void> _respond(bool accept) async {
    final data = widget.notification.data();
    final reference = widget.notification.reference;
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _busy = true);

    try {
      final rideId = data['rideId'].toString();
      final request = JoinRequestModel(
        id: data['requestId'].toString(),
        userId: data['senderId'].toString(),
        userName: (data['senderName'] ?? '').toString(),
        userEmail: '',
        targetType: 'ride',
        targetId: rideId,
        targetName: (data['rideTitle'] ?? 'Ride').toString(),
        ownerId: widget.driverId,
        direction: 'request',
        createdAt:
        (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );

      if (accept) {
        await _service.approveRequest(request, rideId, widget.driverId);
      } else {
        await _service.rejectRequest(request, widget.driverId);
      }

      await reference.update({'read': true});

      messenger.showSnackBar(
        SnackBar(
          content: Text(accept ? 'Request accepted' : 'Request rejected'),
        ),
      );
    } catch (e) {
      final error = e.toString().replaceFirst('Exception: ', '');
      messenger.showSnackBar(
        SnackBar(content: Text('Could not respond: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.notification.data();

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _requestStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _status('Could not load request');
        if (!snapshot.hasData) return const SizedBox.shrink();

        final request = snapshot.data!.data();
        if (request == null) return _status('No longer available');

        // The request document is reused when a passenger asks again,
        // so only the newest notification gets buttons.
        if (request['createdAt'] != data['createdAt']) {
          return _status('Old request');
        }

        final status = request['status']?.toString();

        if (status == 'approved') return _status('Accepted');
        if (status == 'rejected') return _status('Rejected');
        if (status != 'pending') return _status('No longer available');

        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _busy ? null : () => _respond(true),
                style: FilledButton.styleFrom(backgroundColor: _primary),
                child: const Text('Accept'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _respond(false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                ),
                child: const Text('Reject'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _status(String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        label,
        style: const TextStyle(color: _ink, fontWeight: FontWeight.w700),
      ),
    );
  }
}

// ───────────────────────── Empty state ─────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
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
                color: _ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Ride updates will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.blueGrey.shade500),
            ),
          ],
        ),
      ),
    );
  }
}