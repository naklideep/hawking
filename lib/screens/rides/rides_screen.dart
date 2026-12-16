
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';

class RidesScreen extends StatefulWidget {
  final String? inviteId;
  final bool embedded;

  const RidesScreen({
    super.key,
    this.inviteId,
    this.embedded = false,
  });

  @override
  State<RidesScreen> createState() => _RidesScreenState();
}

class _RidesScreenState extends State<RidesScreen> {
  final RideService _service = RideService();
  final TextEditingController _codeController = TextEditingController();

  String? _joiningRideId;
  String? _error;
  String? _notice;
  String? _processingId;

  String get _uid => context.read<AuthProvider>().userModel!.uid;

  @override
  void initState() {
    super.initState();

    if (widget.inviteId != null) {
      _codeController.text = widget.inviteId!;
    }
  }

  String _extractRideId(String value) {
    final input = value.trim();

    if (input.isEmpty) return '';

    final uri = Uri.tryParse(input);

    if (uri != null && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.last;
    }

    return input;
  }

  Future<void> _joinRide() async {
    final rideId = _extractRideId(_codeController.text);

    if (rideId.isEmpty) {
      setState(() {
        _error = 'Enter a ride ID or invitation link.';
        _notice = null;
      });
      return;
    }

    setState(() {
      _joiningRideId = rideId;
      _error = null;
      _notice = null;
    });

    try {
      await _service.join(rideId, _uid);

      if (!mounted) return;

      setState(() {
        _notice = 'Join request sent! Waiting for driver approval.';
        _codeController.clear();
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _joiningRideId = null);
      }
    }
  }

  Future<void> _respondToInvitation(
      Map<String, dynamic> data,
      bool accept,
      ) async {
    final rideId = data['rideId']?.toString();

    if (rideId == null || rideId.isEmpty) return;

    final invitationId = '${rideId}_${_uid}';

    setState(() => _processingId = invitationId);

    try {
      await _service.respondToInvitation(
        rideId: rideId,
        uid: _uid,
        accept: accept,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            accept
                ? 'Invitation accepted!'
                : 'Invitation declined.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to respond: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingId = null);
      }
    }
  }

  Future<void> _respondToJoinRequest(
      Map<String, dynamic> data,
      bool approve,
      ) async {
    final rideId = data['rideId']?.toString();
    final requesterId = data['requesterId']?.toString();

    if (rideId == null || rideId.isEmpty ||
        requesterId == null || requesterId.isEmpty) {
      return;
    }

    final requestId = '${rideId}_$requesterId';

    setState(() => _processingId = requestId);

    try {
      await _service.respondToJoinRequest(
        rideId: rideId,
        uid: requesterId,
        approve: approve,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'Passenger approved!'
                : 'Join request rejected.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to respond: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingId = null);
      }
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ridesStream = _service.rides
        .where('memberIds', arrayContains: _uid)
        .orderBy('createdAt', descending: true)
        .snapshots();

    final content = _buildContent(ridesStream);

    if (widget.embedded) {
      return content;
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FF),
      appBar: AppBar(
        title: const Text('My Rides'),
        backgroundColor: const Color(0xFFF5F7FF),
      ),
      body: content,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/create-ride'),
        icon: const Icon(Icons.add_road),
        label: const Text('Create Ride'),
      ),
    );
  }

  Widget _buildContent(
      Stream<QuerySnapshot<Map<String, dynamic>>> ridesStream,
      ) {
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.embedded) _buildHeader(),
          _buildJoinCard(),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
              children: [
                _buildInbox(),

                const SizedBox(height: 12),

                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'YOUR RIDES',
                    style: TextStyle(
                      color: Color(0xFF777E9A),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.8,
                    ),
                  ),
                ),

                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: ridesStream,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('Unable to load rides.'),
                        ),
                      );
                    }

                    if (snapshot.connectionState ==
                        ConnectionState.waiting) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }

                    final rides = snapshot.data?.docs ?? [];

                    if (rides.isEmpty) {
                      return _buildEmptyState();
                    }

                    return Column(
                      children: rides.map((doc) {
                        final data = doc.data();

                        final isDriver = data['driverId'] == _uid;
                        final isActive = data['active'] == true;

                        final members =
                            (data['memberIds'] as List?)?.length ?? 0;

                        final maxMembers =
                            (data['maxMembers'] as num?)?.toInt() ??
                                defaultMaxMembers;

                        final title =
                            data['title'] ?? 'Untitled ride';

                        return _buildRideCard(
                          rideId: doc.id,
                          title: title.toString(),
                          isDriver: isDriver,
                          isActive: isActive,
                          members: members,
                          maxMembers: maxMembers,
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // INBOX: INVITATIONS AND JOIN REQUESTS
  Widget _buildInbox() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'INVITATIONS & REQUESTS',
            style: TextStyle(
              color: Color(0xFF777E9A),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.8,
            ),
          ),
        ),

        _buildIncomingInvitations(),
        _buildInvitationResponses(),
        _buildIncomingJoinRequests(),
        _buildJoinRequestStatuses(),
      ],
    );
  }

  // PASSENGER: INVITATIONS RECEIVED
  Widget _buildIncomingInvitations() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.invitations
          .where('recipientId', isEqualTo: _uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }

        final docs = snapshot.data!.docs.where(
              (doc) => doc.data()['status'] == 'pending',
        ).toList();

        if (docs.isEmpty) return const SizedBox.shrink();

        return Column(
          children: docs.map((doc) {
            final data = doc.data();

            return _buildActionCard(
              icon: Icons.mail_outline_rounded,
              title: 'Ride invitation',
              subtitle:
              '${data['driverName'] ?? 'Driver'} invited you to ${data['rideTitle'] ?? 'a ride'}.',
              status: 'Waiting for your response',
              color: const Color(0xFF5968D9),
              actions: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _processingId == doc.id
                          ? null
                          : () => _respondToInvitation(data, false),
                      child: const Text('Decline'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _processingId == doc.id
                          ? null
                          : () => _respondToInvitation(data, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF5366D8),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Accept'),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  // DRIVER: INVITATION RESPONSES
  Widget _buildInvitationResponses() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.invitations
          .where('driverId', isEqualTo: _uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }

        final docs = snapshot.data!.docs.where((doc) {
          final status = doc.data()['status'];
          return status == 'accepted' || status == 'declined';
        }).toList();

        if (docs.isEmpty) return const SizedBox.shrink();

        return Column(
          children: docs.map((doc) {
            final data = doc.data();
            final accepted = data['status'] == 'accepted';

            return _buildInfoCard(
              icon: accepted
                  ? Icons.check_circle_outline
                  : Icons.cancel_outlined,
              title: accepted
                  ? 'Invitation accepted'
                  : 'Invitation declined',
              subtitle:
              '${data['recipientName'] ?? 'Passenger'} ${accepted ? 'joined your ride.' : 'declined your invitation.'}',
              color: accepted
                  ? const Color(0xFF159B78)
                  : const Color(0xFF8990A5),
            );
          }).toList(),
        );
      },
    );
  }

  // DRIVER: INCOMING JOIN REQUESTS
  Widget _buildIncomingJoinRequests() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.joinRequests
          .where('driverId', isEqualTo: _uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }

        final docs = snapshot.data!.docs.where(
              (doc) => doc.data()['status'] == 'pending',
        ).toList();

        if (docs.isEmpty) return const SizedBox.shrink();

        return Column(
          children: docs.map((doc) {
            final data = doc.data();

            return _buildActionCard(
              icon: Icons.person_add_alt_1_rounded,
              title: 'New join request',
              subtitle:
              '${data['requesterName'] ?? 'Passenger'} wants to join ${data['rideTitle'] ?? 'your ride'}.',
              status: 'Waiting for your approval',
              color: const Color(0xFF5968D9),
              actions: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _processingId == doc.id
                          ? null
                          : () => _respondToJoinRequest(data, false),
                      child: const Text('Reject'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _processingId == doc.id
                          ? null
                          : () => _respondToJoinRequest(data, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF5366D8),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Approve'),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  // PASSENGER: JOIN REQUEST STATUS
  Widget _buildJoinRequestStatuses() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.joinRequests
          .where('requesterId', isEqualTo: _uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }

        final docs = snapshot.data!.docs.where((doc) {
          final status = doc.data()['status'];
          return status == 'pending' ||
              status == 'approved' ||
              status == 'rejected';
        }).toList();

        if (docs.isEmpty) return const SizedBox.shrink();

        return Column(
          children: docs.map((doc) {
            final data = doc.data();
            final status = data['status'];

            final approved = status == 'approved';
            final rejected = status == 'rejected';

            return _buildInfoCard(
              icon: approved
                  ? Icons.check_circle_outline
                  : rejected
                  ? Icons.cancel_outlined
                  : Icons.hourglass_top_rounded,
              title: approved
                  ? 'Join request approved'
                  : rejected
                  ? 'Join request rejected'
                  : 'Join request pending',
              subtitle:
              approved
                  ? 'Your request for ${data['rideTitle'] ?? 'the ride'} was approved. You can now open the ride.'
                  : rejected
                  ? 'Your request for ${data['rideTitle'] ?? 'the ride'} was rejected.'
                  : 'Waiting for the driver to approve your request.',
              color: approved
                  ? const Color(0xFF159B78)
                  : rejected
                  ? const Color(0xFF8990A5)
                  : const Color(0xFF5968D9),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required String status,
    required Color color,
    required Widget actions,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: const Color(0xFFE6EAF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _inboxIcon(icon, color),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF172044),
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            subtitle,
            style: TextStyle(
              color: Colors.blueGrey.shade600,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 9),
          Text(
            status,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          actions,
        ],
      ),
    );
  }

  Widget _buildInfoCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: const Color(0xFFE6EAF5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _inboxIcon(icon, color),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF172044),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Colors.blueGrey.shade600,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _inboxIcon(IconData icon, Color color) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(
        icon,
        color: color,
        size: 21,
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'YOUR JOURNEYS',
            style: TextStyle(
              color: Color(0xFF777E9A),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 7),
          const Text(
            'My Rides',
            style: TextStyle(
              color: Color(0xFF172044),
              fontSize: 29,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Manage your rides and travel together.',
            style: TextStyle(
              color: Colors.blueGrey.shade500,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _buildJoinCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE6EAF5)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF25376D).withValues(alpha: 0.06),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.link_rounded,
                color: Color(0xFF5968D9),
              ),
              SizedBox(width: 9),
              Text(
                'Join a ride',
                style: TextStyle(
                  color: Color(0xFF172044),
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          TextField(
            controller: _codeController,
            decoration: InputDecoration(
              hintText: 'Ride ID or invitation link',
              prefixIcon: const Icon(Icons.key_rounded),
              filled: true,
              fillColor: const Color(0xFFF5F7FC),
              contentPadding:
              const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 9),
            Text(
              _error!,
              style: const TextStyle(
                color: Colors.red,
                fontSize: 12,
              ),
            ),
          ],
          if (_notice != null) ...[
            const SizedBox(height: 9),
            Text(
              _notice!,
              style: const TextStyle(
                color: Color(0xFF159B78),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed:
              _joiningRideId != null ? null : _joinRide,
              icon: _joiningRideId != null
                  ? const SizedBox(
                width: 17,
                height: 17,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
                  : const Icon(Icons.group_add_rounded),
              label: Text(
                _joiningRideId != null
                    ? 'Sending request...'
                    : 'Request to Join',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF5366D8),
                foregroundColor: Colors.white,
                elevation: 0,
                padding:
                const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRideCard({
    required String rideId,
    required String title,
    required bool isDriver,
    required bool isActive,
    required int members,
    required int maxMembers,
  }) {
    final statusColor = isActive
        ? const Color(0xFF159B78)
        : const Color(0xFF8990A5);

    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: const Color(0xFFE8EBF5)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF25376D).withValues(alpha: 0.045),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(21),
        onTap: () => context.push('/ride/$rideId'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 47,
                    height: 47,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF0FF),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Icon(
                      isDriver
                          ? Icons.drive_eta_rounded
                          : Icons.person_rounded,
                      color: const Color(0xFF5868D8),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF172044),
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          isDriver
                              ? 'You are the driver'
                              : 'You are a passenger',
                          style: TextStyle(
                            color: Colors.blueGrey.shade500,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF9299AE),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    Icons.people_alt_outlined,
                    size: 17,
                    color: Colors.blueGrey.shade400,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$members / $maxMembers members',
                    style: TextStyle(
                      color: Colors.blueGrey.shade600,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isActive ? 'Active' : 'Ended',
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 86,
              height: 86,
              decoration: BoxDecoration(
                color: const Color(0xFFEEF0FF),
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Icon(
                Icons.directions_car_outlined,
                size: 42,
                color: Color(0xFF5968D9),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'No rides yet',
              style: TextStyle(
                color: Color(0xFF172044),
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Create a ride or request to join one.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.blueGrey.shade500,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
