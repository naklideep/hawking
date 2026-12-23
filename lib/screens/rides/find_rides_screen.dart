import 'dart:math' as math;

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

  // Layout constants.
  static const double _maxContentWidth = 1200;
  static const double _cardMaxWidth = 460;
  static const double _cardBaseHeight = 150;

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

  // [fullWidth] is true on narrow cards so long labels never overflow.
  Widget _action(String rideId, String? status, {required bool fullWidth}) {
    final sending = _sending.contains(rideId);

    Widget label(String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    Widget sized(Widget child) =>
        fullWidth ? SizedBox(width: double.infinity, child: child) : child;

    if (status == 'pending') {
      return Chip(
        avatar: const Icon(Icons.hourglass_top_rounded, size: 16),
        label: label('Request pending'),
      );
    }

    if (status == 'rejected') {
      return sized(
        OutlinedButton.icon(
          onPressed: sending ? null : () => _request(rideId),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: label(sending ? 'Sending...' : 'Rejected - request again'),
        ),
      );
    }

    return sized(
      FilledButton.icon(
        onPressed: sending ? null : () => _request(rideId),
        icon: sending
            ? const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
            : const Icon(Icons.send_rounded, size: 18),
        label: label(sending ? 'Sending...' : 'Request to Join'),
      ),
    );
  }

  Widget _rideCard(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      String? status,
      ColorScheme scheme,
      ) {
    final data = doc.data();

    final members = (data['memberIds'] as List?)?.length ?? 0;
    final maxMembers =
        (data['maxMembers'] as num?)?.toInt() ?? defaultMaxMembers;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFE8EBF5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, box) {
            // Narrow card: the button takes the full width.
            final narrow = box.maxWidth < 330;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                        crossAxisAlignment: CrossAxisAlignment.start,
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
                            '$members / $maxMembers seats taken',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                Align(
                  alignment:
                  narrow ? Alignment.center : Alignment.centerRight,
                  child: _action(doc.id, status, fullWidth: narrow),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _message({
    required IconData icon,
    required String title,
    String? subtitle,
  }) {
    final scheme = Theme.of(context).colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: scheme.outline),
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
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
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<Map<String, String>>(
          stream: _statusStream,
          builder: (context, statusSnap) {
            final statuses = statusSnap.data ?? {};

            return StreamBuilder<
                List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
              stream: _ridesStream,
              builder: (context, snap) {
                if (snap.hasError) {
                  return _message(
                    icon: Icons.cloud_off_rounded,
                    title: 'Unable to load rides.',
                    subtitle: 'Check your connection and try again.',
                  );
                }

                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                // Hide my own rides, rides I'm already in, and full rides.
                final rides = snap.data!.where((d) {
                  final data = d.data();
                  final members =
                  List<String>.from(data['memberIds'] ?? []);
                  final maxMembers =
                      (data['maxMembers'] as num?)?.toInt() ??
                          defaultMaxMembers;

                  return data['driverId'] != _user.uid &&
                      !members.contains(_user.uid) &&
                      members.length < maxMembers;
                }).toList();

                if (rides.isEmpty) {
                  return _message(
                    icon: Icons.directions_car_outlined,
                    title: 'No rides available right now.',
                    subtitle: 'Rides posted by drivers will appear here.',
                  );
                }

                return LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth;

                    // Side padding grows on very wide screens so content
                    // stays centred with a sensible maximum width.
                    final basePad = w >= 720 ? 24.0 : 16.0;
                    final side = math.max(
                      basePad,
                      (w - _maxContentWidth) / 2,
                    );

                    // Card height follows the user's text size setting so
                    // nothing overflows with large fonts.
                    final scale = (MediaQuery.textScalerOf(context)
                        .scale(14) /
                        14)
                        .clamp(1.0, 1.6);

                    return CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(side, 16, side, 24),
                          sliver: SliverGrid(
                            gridDelegate:
                            SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: _cardMaxWidth,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              mainAxisExtent: _cardBaseHeight * scale,
                            ),
                            delegate: SliverChildBuilderDelegate(
                                  (context, i) {
                                final doc = rides[i];
                                return _rideCard(
                                  doc,
                                  statuses[doc.id],
                                  scheme,
                                );
                              },
                              childCount: rides.length,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}