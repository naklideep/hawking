
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';

class RidesScreen extends StatefulWidget {
  final String? inviteId;

  const RidesScreen({
    super.key,
    this.inviteId,
  });

  @override
  State<RidesScreen> createState() => _RidesScreenState();
}

class _RidesScreenState extends State<RidesScreen> {
  final RideService _service = RideService();
  final TextEditingController _codeController = TextEditingController();

  String? _joiningRideId;
  String? _error;

  String get _uid =>
      context.read<AuthProvider>().userModel!.uid;

  @override
  void initState() {
    super.initState();

    if (widget.inviteId != null) {
      _codeController.text = widget.inviteId!;
    }
  }

  /// Accept either a ride ID or a pubsubride:// invitation link.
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Rides'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/create-ride'),
        icon: const Icon(Icons.add_road),
        label: const Text('Create Ride'),
      ),
      body: SafeArea(
        child: Column(
          children: [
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

                  if (snapshot.connectionState ==
                      ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  final rides = snapshot.data?.docs ?? [];

                  if (rides.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.directions_car_outlined,
                              size: 64,
                              color: Colors.grey,
                            ),
                            SizedBox(height: 16),
                            Text(
                              'No rides yet',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Create a ride or join one using an invitation.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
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

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(14),
                          leading: CircleAvatar(
                            child: Icon(
                              isDriver
                                  ? Icons.drive_eta
                                  : Icons.person,
                            ),
                          ),
                          title: Text(
                            data['title'] ?? 'Untitled ride',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isDriver
                                      ? 'You are the driver'
                                      : 'You are a passenger',
                                ),
                                const SizedBox(height: 4),
                                Text('Members: $members / $maxMembers'),
                                const SizedBox(height: 4),
                                Text(
                                  isActive ? 'Active' : 'Ended',
                                  style: TextStyle(
                                    color: isActive
                                        ? Colors.green
                                        : Colors.grey,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            context.push('/ride/${doc.id}');
                          },
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJoinCard() {
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.link),
                SizedBox(width: 8),
                Text(
                  'Join a Ride',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _codeController,
              decoration: const InputDecoration(
                hintText: 'Enter ride ID or invitation link',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.key),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: Colors.red),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _joiningRideId != null ? null : _joinRide,
                icon: _joiningRideId != null
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                )
                    : const Icon(Icons.group_add),
                label: Text(
                  _joiningRideId != null
                      ? 'Joining...'
                      : 'Join Ride',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
