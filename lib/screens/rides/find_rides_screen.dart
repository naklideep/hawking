import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';

class FindRidesScreen extends StatefulWidget {
  const FindRidesScreen({super.key});

  @override
  State<FindRidesScreen> createState() => _FindRidesScreenState();
}

class _FindRidesScreenState extends State<FindRidesScreen> {
  final RideService _service = RideService();

  late final _user = context.read<AuthProvider>().userModel!;

  // Created once so rebuilds don't restart the streams.
  late final Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  _ridesStream = _service.availableRides();

  late final Stream<Map<String, String>> _statusStream =
  _service.myRequestStatuses(_user.uid);

  final Set<String> _sending = {};

  Future<void> _request(String rideId) async {
    setState(() => _sending.add(rideId));

    try {
      await _service.sendRideRequest(
        rideId: rideId,
        uid: _user.uid,
        name: _user.displayName,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Request sent to the driver.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(e.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _sending.remove(rideId));
    }
  }

  Widget _action(String rideId, String? status) {
    final sending = _sending.contains(rideId);

    if (status == 'pending') {
      return const Chip(
        avatar: Icon(Icons.hourglass_top_rounded, size: 16),
        label: Text('Request pending'),
      );
    }

    if (status == 'rejected') {
      return OutlinedButton.icon(
        onPressed: sending ? null : () => _request(rideId),
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: Text(sending ? 'Sending...' : 'Rejected - request again'),
      );
    }

    return FilledButton.icon(
      onPressed: sending ? null : () => _request(rideId),
      icon: sending
          ? const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      )
          : const Icon(Icons.send_rounded, size: 18),
      label: Text(sending ? 'Sending...' : 'Request to Join'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FF),
      appBar: AppBar(
        title: const Text('Find a Ride'),
        backgroundColor: const Color(0xFFF5F7FF),
      ),
      body: StreamBuilder<Map<String, String>>(
        stream: _statusStream,
        builder: (context, statusSnap) {
          final statuses = statusSnap.data ?? {};

          return StreamBuilder<
              List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
            stream: _ridesStream,
            builder: (context, snap) {
              if (snap.hasError) {
                return const Center(child: Text('Unable to load rides.'));
              }

              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              // Hide my own rides, rides I'm already in, and full rides.
              final rides = snap.data!.where((d) {
                final data = d.data();
                final members = List<String>.from(data['memberIds'] ?? []);
                final max = (data['maxMembers'] as num?)?.toInt() ??
                    defaultMaxMembers;

                return data['driverId'] != _user.uid &&
                    !members.contains(_user.uid) &&
                    members.length < max;
              }).toList();

              if (rides.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.directions_car_outlined,
                          size: 48,
                          color: scheme.outline,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No rides available right now.',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Rides posted by drivers will appear here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: rides.length,
                itemBuilder: (context, i) {
                  final doc = rides[i];
                  final data = doc.data();

                  final members = (data['memberIds'] as List?)?.length ?? 0;
                  final max = (data['maxMembers'] as num?)?.toInt() ??
                      defaultMaxMembers;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    elevation: 0,
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: const BorderSide(color: Color(0xFFE8EBF5)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF0FF),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.drive_eta_rounded,
                                  color: Color(0xFF5868D8),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                  CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      data['title']?.toString() ?? 'Ride',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '$members / $max seats taken',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: _action(doc.id, statuses[doc.id]),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}