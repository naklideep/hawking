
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
      setState(() => _error = 'Enter a ride ID or invitation link.');
      return;
    }

    setState(() {
      _joiningRideId = rideId;
      _error = null;
    });

    try {
      await _service.join(rideId, _uid);

      if (!mounted) return;

      context.push('/ride/$rideId');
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
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: ridesStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Unable to load rides.'),
                  );
                }

                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final rides = snapshot.data?.docs ?? [];

                if (rides.isEmpty) {
                  return _buildEmptyState();
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                  itemCount: rides.length,
                  itemBuilder: (context, index) {
                    final doc = rides[index];
                    final data = doc.data();

                    final isDriver = data['driverId'] == _uid;
                    final isActive = data['active'] == true;

                    final members =
                        (data['memberIds'] as List?)?.length ?? 0;

                    final maxMembers =
                        (data['maxMembers'] as num?)?.toInt() ??
                            defaultMaxMembers;

                    final title = data['title'] ?? 'Untitled ride';

                    return _buildRideCard(
                      rideId: doc.id,
                      title: title.toString(),
                      isDriver: isDriver,
                      isActive: isActive,
                      members: members,
                      maxMembers: maxMembers,
                    );
                  },
                );
              },
            ),
          ),
        ],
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
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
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
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _joiningRideId != null ? null : _joinRide,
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
                _joiningRideId != null ? 'Joining...' : 'Join Ride',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF5366D8),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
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
                          isDriver ? 'You are the driver' : 'You are a passenger',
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
              'Create a ride or join one using an invitation.',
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
