import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../models/join_request_model.dart'; // adjust path if needed
import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';

class RideScreen extends StatefulWidget {
  final String rideId;

  const RideScreen({
    super.key,
    required this.rideId,
  });

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> {
  late final _user = context.read<AuthProvider>().userModel!;

  late final DocumentReference<Map<String, dynamic>> _ride =
  RideService().rides.doc(widget.rideId);

  final TextEditingController _messageController = TextEditingController();

  final MapController _mapController = MapController();

  StreamSubscription? _rideSub;
  StreamSubscription? _gpsSub;
  StreamSubscription? _locationSub;

  // Passengers already told that the driver is near the pickup point.
  final Set<String> _notifiedNearby = {};

  Map<String, dynamic>? _data;
  Map<String, Map<String, dynamic>> _others = {};

  LatLng? _myLocation;

  String? _notice;

  bool _startingLocation = false;
  bool _sending = false;
  bool _endingRide = false;
  bool _leavingRide = false;
  bool _removed = false;

  // Created once so rebuilds (GPS / location updates) don't restart them,
  // which caused the chat and member cards to flicker.
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _messagesStream =
  _ride
      .collection('messages')
      .orderBy('sentAt', descending: true)
      .limit(100)
      .snapshots();

  // Pending passenger requests (driver only sees the panel).
  late final Stream<List<JoinRequestModel>> _requestsStream =
  RideService().pendingRequests(widget.rideId, _user.uid);

  // Notifications addressed to the current user.
  late final Stream<QuerySnapshot<Map<String, dynamic>>>
  _notificationsStream = _ride
      .collection('notifications')
      .where('recipientId', isEqualTo: _user.uid)
      .snapshots();

  final Map<String, Stream<DocumentSnapshot<Map<String, dynamic>>>>
  _profileStreams = {};

  Stream<DocumentSnapshot<Map<String, dynamic>>> _profileStream(
      String uid,
      ) {
    return _profileStreams.putIfAbsent(
      uid,
          () => FirebaseFirestore.instance
          .collection('publicProfiles')
          .doc(uid)
          .snapshots(),
    );
  }

  // One live attendance stream per member. Missing records default to Present,
  // which keeps older rides compatible while new joins are initialized in
  // RideService.approveRequest().
  final Map<String, Stream<DocumentSnapshot<Map<String, dynamic>>>>
  _attendanceStreams = {};

  Stream<DocumentSnapshot<Map<String, dynamic>>> _attendanceStream(
      String uid,
      ) {
    return _attendanceStreams.putIfAbsent(
      uid,
          () => _ride.collection('attendance').doc(uid).snapshots(),
    );
  }

  bool get _isDriver => _data?['driverId'] == _user.uid;

  List<String> get _memberIds {
    final ids = _data?['memberIds'] as List? ?? [];
    return ids.map((id) => id.toString()).toList();
  }

  @override
  void initState() {
    super.initState();

    _rideSub = _ride.snapshots().listen(
          (snapshot) {
        if (!mounted) return;

        if (!snapshot.exists) {
          setState(() {
            _data = null;
            _notice = 'This ride no longer exists.';
          });

          _stopLocationSharing();
          return;
        }

        final newData = snapshot.data()!;
        final wasActive = _data?['active'] == true;
        final wasMember = _memberIds.contains(_user.uid);

        final members = (newData['memberIds'] as List? ?? [])
            .map((id) => id.toString())
            .toList();

        final isMember = members.contains(_user.uid);

        setState(() {
          _data = newData;
          _notice = null;
        });

        if (!isMember) {
          _stopLocationSharing();

          if (wasMember && !_removed) {
            _removed = true;

            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  behavior: SnackBarBehavior.floating,
                  content: Text(
                    'You are no longer a member of this ride.',
                  ),
                ),
              );

              Navigator.of(context).pop();
            });
          }

          return;
        }

        if (newData['active'] != true) {
          _stopLocationSharing();
          return;
        }

        if (!wasActive) {
          _watchOtherLocations();
          _shareLocation();
        }
      },
      onError: (error) {
        _show('Unable to load ride: $error');
      },
    );
  }

  // WATCH ALL MEMBER LOCATIONS
  void _watchOtherLocations() {
    _locationSub?.cancel();

    final locations = _ride.collection('locations');

    _locationSub = locations.snapshots().listen(
          (snapshot) {
        if (!mounted) return;

        setState(() {
          _others = {
            for (final doc in snapshot.docs)
              if (doc.id != _user.uid) doc.id: doc.data(),
          };
        });
      },
      onError: (error) {
        _show('Location error: $error');
      },
    );
  }

  // SHARE CURRENT LOCATION
  Future<void> _shareLocation() async {
    if (_startingLocation) return;

    _startingLocation = true;

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        _show('Please turn on your device location.');
        return;
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _show('Allow location permission to share your position.');
        return;
      }

      if (!mounted ||
          _data?['active'] != true ||
          !_memberIds.contains(_user.uid)) {
        return;
      }

      _gpsSub?.cancel();

      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).listen(
            (position) async {
          if (!mounted ||
              _data?['active'] != true ||
              !_memberIds.contains(_user.uid)) {
            return;
          }

          final point = LatLng(
            position.latitude,
            position.longitude,
          );

          setState(() => _myLocation = point);
          _checkNearbyPickup(point);

          try {
            await _ride.collection('locations').doc(_user.uid).set({
              'point': toGeo(point),
              'name': _user.displayName,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          } catch (error) {
            _show('Unable to update location: $error');
          }
        },
        onError: (error) {
          _show('GPS error: $error');
        },
      );
    } catch (error) {
      _show('Location error: $error');
    } finally {
      _startingLocation = false;
    }
  }

  void _stopLocationSharing() {
    _gpsSub?.cancel();
    _gpsSub = null;

    _locationSub?.cancel();
    _locationSub = null;

    if (mounted) {
      setState(() {
        _others = {};
        _myLocation = null;
      });
    }
  }

  void _show(String message) {
    if (!mounted) return;
    setState(() => _notice = message);
  }

  // UI ONLY: dismiss the inline notice
  void _dismissNotice() {
    if (!mounted) return;
    setState(() => _notice = null);
  }

  // FOCUS MAP ON A MEMBER
  void _focusMember(String uid) {
    LatLng? point;

    if (uid == _user.uid) {
      point = _myLocation;
    } else {
      final location = _others[uid];
      final geo = location?['point'];

      if (geo is GeoPoint) {
        point = toLatLng(geo);
      }
    }

    if (point == null) {
      _show('This member has not shared a location yet.');
      return;
    }

    HapticFeedback.selectionClick();
    _mapController.move(point, 16);
  }

  // UI ONLY: re-fit the camera on the route or destination
  void _fitRoute(List<LatLng> route, LatLng? endPoint) {
    HapticFeedback.selectionClick();

    if (route.length >= 2) {
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: route,
          padding: const EdgeInsets.all(40),
        ),
      );
    } else if (endPoint != null) {
      _mapController.move(endPoint, 15);
    }
  }

  // PASSENGERS CAN UPDATE ONLY THEIR OWN ATTENDANCE.
  Future<void> _setMyAttendance(String status) async {
    if (_isDriver || (status != 'present' && status != 'absent')) return;

    try {
      final attendanceRef =
      _ride.collection('attendance').doc(_user.uid);

      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final rideSnapshot = await transaction.get(_ride);

        if (!rideSnapshot.exists) {
          throw Exception('This ride no longer exists.');
        }

        final rideData = rideSnapshot.data()!;
        final memberIds = (rideData['memberIds'] as List? ?? [])
            .map((id) => id.toString())
            .toList();

        if (rideData['active'] != true || !memberIds.contains(_user.uid)) {
          throw Exception('You are not an active member of this ride.');
        }

        transaction.set(attendanceRef, {
          'status': status,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            status == 'absent'
                ? 'You marked yourself absent.'
                : 'You marked yourself present.',
          ),
        ),
      );
    } catch (error) {
      _show(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  // APPROVE PASSENGER REQUEST - DRIVER ONLY
  Future<void> _approveRequest(JoinRequestModel request) async {
    try {
      await RideService().approveRequest(request, widget.rideId, _user.uid);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('${request.userName} added to the ride.'),
        ),
      );
    } catch (error) {
      _show(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  // DECLINE PASSENGER REQUEST - DRIVER ONLY
  Future<void> _rejectRequest(JoinRequestModel request) async {
    try {
      await RideService().rejectRequest(request, _user.uid);
    } catch (error) {
      _show('Unable to decline request: $error');
    }
  }

  // REMOVE PASSENGER - DRIVER ONLY
  Future<void> _removeMember(String uid, String name) async {
    if (!_isDriver || uid == _user.uid) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.person_remove_alt_1_rounded),
        title: const Text('Remove passenger?'),
        content: Text(
          'Remove $name from this ride?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      // One batch: remove the member and their last known location.
      final batch = FirebaseFirestore.instance.batch();

      batch.update(_ride, {
        'memberIds': FieldValue.arrayRemove([uid]),
      });
      batch.delete(_ride.collection('locations').doc(uid));

      await batch.commit();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('$name removed from ride.'),
        ),
      );
    } catch (error) {
      _show('Unable to remove passenger: $error');
    }
  }

  // LEAVE RIDE - PASSENGER ONLY
  Future<void> _leaveRide() async {
    if (_isDriver || _leavingRide) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.logout_rounded),
        title: const Text('Leave this ride?'),
        content: const Text(
          'You will be removed from this ride and '
              'will stop sharing your location.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave Ride'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _leavingRide = true);

    try {
      // Stop the GPS stream first so it cannot write a location
      // after we are no longer a member.
      _stopLocationSharing();

      // One batch: the location delete is checked against the state
      // before the batch, when we are still a member.
      final batch = FirebaseFirestore.instance.batch();

      batch.delete(_ride.collection('locations').doc(_user.uid));
      batch.update(_ride, {
        'memberIds': FieldValue.arrayRemove([_user.uid]),
      });

      await batch.commit();

      if (!mounted) return;

      Navigator.of(context).pop();
    } catch (error) {
      _show('Unable to leave ride: $error');
    } finally {
      if (mounted) {
        setState(() => _leavingRide = false);
      }
    }
  }

  // DRIVER ONLY: tell each passenger once when the driver is near
  // the common pickup point.
  void _checkNearbyPickup(LatLng me) {
    if (!_isDriver || _data?['active'] != true) return;

    final geo = _data?['pickup'];
    if (geo is! GeoPoint) return;

    const distance = Distance();
    final meters = distance.as(LengthUnit.Meter, me, toLatLng(geo));

    if (meters > RideService.nearbyMeters) return;

    for (final uid in _memberIds) {
      if (uid == _user.uid || _notifiedNearby.contains(uid)) continue;

      _notifiedNearby.add(uid);

      RideService()
          .sendPickupNearby(
        rideId: widget.rideId,
        driverId: _user.uid,
        passengerId: uid,
        meters: meters,
      )
          .catchError((_) {
        _notifiedNearby.remove(uid);
      });
    }
  }

  // FOCUS MAP ON THE PICKUP POINT
  void _focusPickup(LatLng point) {
    HapticFeedback.selectionClick();
    _mapController.move(point, 16);
  }

  // NOTIFICATION BELL
  Widget _notificationBell() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _notificationsStream,
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];
        final unread = docs.where((d) => d.data()['read'] != true).length;

        return IconButton(
          tooltip: 'Notifications',
          onPressed: _showNotifications,
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: const Icon(Icons.notifications_rounded),
          ),
        );
      },
    );
  }

  void _showNotifications() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _notificationsStream,
          builder: (context, snapshot) {
            final docs = (snapshot.data?.docs ?? []).toList()
              ..sort((a, b) {
                final at = (a.data()['createdAt'] as Timestamp?)
                    ?.millisecondsSinceEpoch ??
                    0;
                final bt = (b.data()['createdAt'] as Timestamp?)
                    ?.millisecondsSinceEpoch ??
                    0;
                return bt.compareTo(at);
              });

            if (docs.isEmpty) {
              return const SizedBox(
                height: 160,
                child: Center(child: Text('No notifications yet.')),
              );
            }

            return ListView.builder(
              shrinkWrap: true,
              itemCount: docs.length,
              itemBuilder: (context, i) {
                final n = docs[i].data();
                final unread = n['read'] != true;

                return ListTile(
                  leading: Icon(
                    n['type'] == 'pickup_nearby'
                        ? Icons.directions_car_rounded
                        : Icons.alt_route_rounded,
                    color: unread ? Colors.teal : null,
                  ),
                  title: Text(
                    n['message']?.toString() ?? 'Notification',
                    style: TextStyle(
                      fontWeight:
                      unread ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  trailing: Text(
                    _timeLabel(n['createdAt']),
                    style: const TextStyle(fontSize: 11),
                  ),
                );
              },
            );
          },
        );
      },
    ).whenComplete(() {
      // Mark as read after the sheet closes so unread items stay
      // highlighted while it is open.
      RideService()
          .markNotificationsRead(widget.rideId, _user.uid)
          .catchError((_) {});
    });
  }

  // SEND CHAT MESSAGE
  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();

    if (text.isEmpty || _sending) return;

    if (_data?['active'] != true) {
      _show('This ride has ended.');
      return;
    }

    if (!_memberIds.contains(_user.uid)) {
      _show('You are no longer a member of this ride.');
      return;
    }

    setState(() => _sending = true);

    _messageController.clear();

    try {
      await _ride.collection('messages').add({
        'senderId': _user.uid,
        'name': _user.displayName,
        'text': text,
        'sentAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      if (mounted) {
        _messageController.text = text;
        _show('Unable to send message: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  // END RIDE
  Future<void> _endRide() async {
    if (!_isDriver || _endingRide) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.flag_rounded),
        title: const Text('End this ride?'),
        content: const Text(
          'Passengers will no longer be able to share locations '
              'or send messages in this ride.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End Ride'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _endingRide = true);

    try {
      await RideService().endRide(widget.rideId);
    } catch (error) {
      _show('Unable to end ride: $error');
    } finally {
      if (mounted) {
        setState(() => _endingRide = false);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // UI HELPERS (presentation only)
  // ---------------------------------------------------------------------------

  String _timeLabel(dynamic timestamp) {
    if (timestamp is! Timestamp) return '';
    final date = timestamp.toDate();
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  Widget _appBarSpinner() {
    return const SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }

  Widget _mapButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surface,
      elevation: 3,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: scheme.onSurface),
      ),
    );
  }

  Widget _statusPill({
    required bool active,
    required bool sharing,
  }) {
    final scheme = Theme.of(context).colorScheme;

    final Color dot;
    final String label;

    if (!active) {
      dot = Colors.grey;
      label = 'Ride ended';
    } else if (sharing) {
      dot = Colors.green;
      label = 'Sharing live location';
    } else {
      dot = Colors.orange;
      label = 'Getting your location...';
    }

    return Material(
      color: scheme.surface.withValues(alpha: 0.95),
      elevation: 3,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: dot),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _roleChip(bool driver) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: driver
            ? Colors.deepPurple.withValues(alpha: 0.12)
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            driver ? Icons.directions_car_rounded : Icons.person_rounded,
            size: 13,
            color: driver ? Colors.deepPurple : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(
            driver ? 'Driver' : 'Passenger',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: driver ? Colors.deepPurple : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  // PENDING RIDE REQUESTS PANEL (driver only)
  Widget _requestsPanel() {
    final scheme = Theme.of(context).colorScheme;

    return StreamBuilder<List<JoinRequestModel>>(
      stream: _requestsStream,
      builder: (context, snapshot) {
        final requests = snapshot.data ?? [];
        if (requests.isEmpty) return const SizedBox.shrink();

        return Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 150),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          color: scheme.tertiaryContainer.withValues(alpha: 0.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.how_to_reg_rounded, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Ride requests (${requests.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: requests.length,
                  itemBuilder: (context, i) {
                    final r = requests[i];
                    final hasPhoto = r.userPhotoUrl?.isNotEmpty ?? false;

                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundImage:
                        hasPhoto ? NetworkImage(r.userPhotoUrl!) : null,
                        child: hasPhoto
                            ? null
                            : const Icon(Icons.person, size: 18),
                      ),
                      title: Text(
                        r.userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: r.message == null
                          ? null
                          : Text(
                        r.message!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Decline',
                            onPressed: () => _rejectRequest(r),
                            icon: Icon(
                              Icons.close_rounded,
                              color: scheme.error,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Approve',
                            onPressed: () => _approveRequest(r),
                            icon: const Icon(
                              Icons.check_circle_rounded,
                              color: Colors.green,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // MEMBER CARD: attendance (red/green) is separate from GPS presence.
  Widget _memberCard(
      String uid,
      String driverId,
      bool active,
      ) {
    final isMe = uid == _user.uid;
    final isDriver = uid == driverId;

    final location = isMe ? null : _others[uid];
    final geo = isMe ? null : location?['point'];

    DateTime? updatedAt;
    final timestamp = location?['updatedAt'];
    if (timestamp is Timestamp) updatedAt = timestamp.toDate();

    final isLive = isMe
        ? _myLocation != null
        : geo is GeoPoint &&
        updatedAt != null &&
        DateTime.now().difference(updatedAt).inSeconds < 60;

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _attendanceStream(uid),
      builder: (context, attendanceSnapshot) {
        final attendanceData = attendanceSnapshot.data?.data();
        final attendanceStatus = attendanceData?['status']?.toString();
        final attendanceKnown = !attendanceSnapshot.hasError;
        final isPresent = attendanceStatus != 'absent';
        final attendanceColor = !attendanceKnown
            ? Theme.of(context).colorScheme.outline
            : isPresent
            ? Colors.green
            : Colors.red;

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _profileStream(uid),
          builder: (context, snapshot) {
            final scheme = Theme.of(context).colorScheme;
            final profile = snapshot.data?.data();
            final name = profile?['displayName']?.toString() ??
                (isMe ? _user.displayName : 'Member');
            final username = profile?['username']?.toString() ?? '';
            final photoURL = profile?['photoURL']?.toString();
            final hasPhoto = photoURL != null && photoURL.isNotEmpty;

            return Container(
              width: 200,
              margin: const EdgeInsets.only(right: 10),
              child: Material(
                color: isMe
                    ? scheme.primaryContainer.withValues(alpha: 0.55)
                    : scheme.surface,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: attendanceColor, width: 1.8),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    _focusMember(uid);
                    _showMemberDetails(uid);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: attendanceColor,
                                      width: 2.5,
                                    ),
                                  ),
                                  child: CircleAvatar(
                                    radius: 18,
                                    backgroundImage:
                                    hasPhoto ? NetworkImage(photoURL!) : null,
                                    child: hasPhoto
                                        ? null
                                        : const Icon(Icons.person),
                                  ),
                                ),
                                Positioned(
                                  right: -1,
                                  bottom: -1,
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: isLive ? Colors.green : Colors.grey,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: scheme.surface,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isMe ? '$name (You)' : name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                  if (username.isNotEmpty)
                                    Text(
                                      '@$username',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (_isDriver && !isDriver && active)
                              SizedBox(
                                width: 28,
                                height: 28,
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  tooltip: 'Remove passenger',
                                  onPressed: () => _removeMember(uid, name),
                                  icon: Icon(
                                    Icons.person_remove_alt_1,
                                    size: 18,
                                    color: scheme.error,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            _roleChip(isDriver),
                            const Spacer(),
                            Icon(
                              !attendanceKnown
                                  ? Icons.help_outline
                                  : isPresent
                                  ? Icons.check_circle
                                  : Icons.cancel,
                              color: attendanceColor,
                              size: 14,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              !attendanceKnown
                                  ? 'Unknown'
                                  : isPresent
                                  ? 'Present'
                                  : 'Absent',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: attendanceColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.circle,
                              size: 8,
                              color: isLive ? Colors.green : Colors.grey,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isLive ? 'Live location' : 'Offline',
                              style: TextStyle(
                                fontSize: 10,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }


  void _showMemberDetails(String uid) {
    final isDriver = uid == _data?['driverId'];
    final isMe = uid == _user.uid;

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          future: FirebaseFirestore.instance
              .collection('publicProfiles')
              .doc(uid)
              .get()
              .timeout(const Duration(seconds: 10)),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: CircularProgressIndicator()),
              );
            }

            if (snapshot.hasError) {
              return const Padding(
                padding: EdgeInsets.all(30),
                child: Center(
                  child: Text('Could not load profile. Please try again.'),
                ),
              );
            }

            final profile = snapshot.data?.data() ?? {};
            final name = profile['displayName']?.toString() ??
                (isMe ? _user.displayName : 'Member');
            final username = profile['username']?.toString() ?? '';
            final photo = profile['photoURL']?.toString();

            final location = isMe ? null : _others[uid];
            final geo = location?['point'];
            final timestamp = location?['updatedAt'];
            final isLive = isMe
                ? _myLocation != null
                : geo is GeoPoint &&
                timestamp is Timestamp &&
                DateTime.now()
                    .difference(timestamp.toDate())
                    .inSeconds <
                    60;

            final active = _data?['active'] == true;
            final isCurrentMember = _memberIds.contains(_user.uid);

            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 30),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 40,
                    backgroundImage: photo != null && photo.isNotEmpty
                        ? NetworkImage(photo)
                        : null,
                    child: photo == null || photo.isEmpty
                        ? const Icon(Icons.person, size: 40)
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (username.isNotEmpty) Text('@$username'),
                  const SizedBox(height: 12),
                  _roleChip(isDriver),
                  const SizedBox(height: 12),

                  // Attendance is live for everyone viewing this profile.
                  StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                    stream: _attendanceStream(uid),
                    builder: (context, attendanceSnapshot) {
                      final status = attendanceSnapshot.data
                          ?.data()?['status']
                          ?.toString();
                      final known = !attendanceSnapshot.hasError;
                      final isPresent = status != 'absent';
                      final attendanceColor = !known
                          ? Theme.of(context).colorScheme.outline
                          : isPresent
                          ? Colors.green
                          : Colors.red;

                      return Column(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              !known
                                  ? Icons.help_outline
                                  : isPresent
                                  ? Icons.check_circle
                                  : Icons.cancel,
                              color: attendanceColor,
                            ),
                            title: const Text('Attendance'),
                            subtitle: Text(
                              !known
                                  ? 'Unable to load attendance'
                                  : isPresent
                                  ? 'Present'
                                  : 'Absent',
                              style: TextStyle(
                                color: attendanceColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (isMe &&
                              !isDriver &&
                              active &&
                              isCurrentMember)
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: isPresent
                                      ? Colors.red
                                      : Colors.green,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: !known
                                    ? null
                                    : () => _setMyAttendance(
                                  isPresent ? 'absent' : 'present',
                                ),
                                icon: Icon(
                                  isPresent
                                      ? Icons.event_busy
                                      : Icons.event_available,
                                ),
                                label: Text(
                                  isPresent
                                      ? 'Mark Myself Absent'
                                      : 'Mark Myself Present',
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.circle,
                      size: 13,
                      color: isLive ? Colors.green : Colors.grey,
                    ),
                    title: const Text('Location status'),
                    subtitle: Text(
                      isLive
                          ? 'Sharing live location'
                          : 'Offline / Location unavailable',
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.access_time),
                    title: const Text('Last location update'),
                    subtitle: Text(
                      _timeLabel(timestamp).isEmpty
                          ? 'No recent location update'
                          : _timeLabel(timestamp),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }


  Marker _marker(
      LatLng point,
      IconData icon,
      Color color,
      String label, {
        VoidCallback? onTap,
      }) {
    return Marker(
      point: point,
      width: 110,
      height: 70,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(icon, color: Colors.white, size: 18),
            ),
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 7,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.black,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
  Widget _chatBubble(Map<String, dynamic> message) {
    final scheme = Theme.of(context).colorScheme;
    final isMe = message['senderId'] == _user.uid;
    final time = _timeLabel(message['sentAt']);

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 3,
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: isMe
                ? scheme.primaryContainer
                : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isMe ? 16 : 4),
              bottomRight: Radius.circular(isMe ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isMe)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    message['name']?.toString() ?? 'Member',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: scheme.primary,
                    ),
                  ),
                ),
              Text(
                message['text']?.toString() ?? '',
                style: const TextStyle(fontSize: 14.5),
              ),
              if (time.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      time,
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _centeredMessage(IconData icon, String text) {
    final scheme = Theme.of(context).colorScheme;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 36, color: scheme.outline),
          const SizedBox(height: 8),
          Text(
            text,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _rideSub?.cancel();
    _gpsSub?.cancel();
    _locationSub?.cancel();
    _messageController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final data = _data;

    if (data == null) {
      final missing = _notice != null;

      return Scaffold(
        appBar: AppBar(title: const Text('Ride')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (missing)
                  Icon(
                    Icons.route_outlined,
                    size: 48,
                    color: scheme.outline,
                  )
                else
                  const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(
                  _notice ?? 'Loading ride...',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                if (missing) ...[
                  const SizedBox(height: 16),
                  FilledButton.tonal(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('Go back'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final active = data['active'] == true;

    final members = _memberIds;
    final driverId = data['driverId']?.toString() ?? '';

    final maxMembers = (data['maxMembers'] as num?)?.toInt() ?? 4;

    final route = [
      for (final point in (data['route'] as List? ?? []))
        if (point is GeoPoint) toLatLng(point),
    ];

    final endPoint =
    data['end'] is GeoPoint ? toLatLng(data['end'] as GeoPoint) : null;

    final pickupPoint = data['pickup'] is GeoPoint
        ? toLatLng(data['pickup'] as GeoPoint)
        : null;

    final seatsLeft = (maxMembers - members.length).clamp(0, 99);

    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

    final markers = <Marker>[
      if (endPoint != null)
        _marker(
          endPoint,
          Icons.flag,
          Colors.red,
          'Destination',
        ),
      if (pickupPoint != null)
        _marker(
          pickupPoint,
          Icons.location_on,
          Colors.teal,
          'Pickup point',
        ),
      for (final entry in _others.entries)
        if (entry.value['point'] is GeoPoint)
          _marker(
            toLatLng(entry.value['point'] as GeoPoint),
            entry.key == driverId
                ? Icons.directions_car
                : Icons.person_pin_circle,
            entry.key == driverId ? Colors.deepPurple : Colors.deepOrange,
            entry.value['name']?.toString() ?? 'Member',
            onTap: () => _showMemberDetails(entry.key),
          ),
      if (_myLocation != null)
        _marker(
          _myLocation!,
          Icons.my_location,
          Colors.blue,
          'You',
          onTap: () => _showMemberDetails(_user.uid),
        ),
    ];

    final isMember = members.contains(_user.uid);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              data['title']?.toString() ?? 'Ride',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              active
                  ? '${members.length} of $maxMembers members'
                  : 'Ride ended',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.normal,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (isMember) _notificationBell(),
          if (active && _isDriver)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: scheme.error,
                  backgroundColor: scheme.errorContainer.withValues(alpha: 0.5),
                ),
                onPressed: _endingRide ? null : _endRide,
                icon: _endingRide
                    ? _appBarSpinner()
                    : const Icon(Icons.stop_circle_outlined, size: 18),
                label: const Text('End Ride'),
              ),
            ),
          if (active && !_isDriver)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: scheme.error,
                  backgroundColor: scheme.errorContainer.withValues(alpha: 0.5),
                ),
                onPressed: _leavingRide ? null : _leaveRide,
                icon: _leavingRide
                    ? _appBarSpinner()
                    : const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Leave'),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (!active)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              color: scheme.surfaceContainerHighest,
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('This ride has ended.'),
                  ),
                ],
              ),
            ),

          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: _notice == null
                ? const SizedBox(width: double.infinity)
                : Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
              color: scheme.errorContainer,
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 20,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _notice!,
                      style: TextStyle(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Dismiss',
                    onPressed: _dismissNotice,
                    icon: Icon(
                      Icons.close,
                      size: 18,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // VEHICLE DETAILS + SEATS
          if (data['vehicleName'] != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  const Icon(Icons.directions_car_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${data['vehicleName']}  \u2022  ${data['vehicleNumber'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Text(
                    !active
                        ? ''
                        : seatsLeft == 0
                        ? 'Full'
                        : '$seatsLeft seat${seatsLeft == 1 ? '' : 's'} left',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: seatsLeft == 0 ? scheme.error : Colors.green,
                    ),
                  ),
                ],
              ),
            ),

          // MAP
          Expanded(
            flex: keyboardOpen ? 1 : 3,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCameraFit: route.length >= 2
                        ? CameraFit.coordinates(
                      coordinates: route,
                      padding: const EdgeInsets.all(40),
                    )
                        : CameraFit.bounds(
                      bounds: LatLngBounds(
                        endPoint ?? const LatLng(21.1702, 72.8311),
                        endPoint ?? const LatLng(21.1702, 72.8311),
                      ),
                      padding: const EdgeInsets.all(40),
                    ),
                    initialCenter: const LatLng(21.1702, 72.8311),
                    initialZoom: 12,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.pubsub.pubsub_chat',
                    ),
                    if (route.length >= 2)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: route,
                            strokeWidth: 5,
                            color: Colors.indigo,
                            borderStrokeWidth: 2,
                            borderColor: Colors.white,
                          ),
                        ],
                      ),
                    MarkerLayer(markers: markers),
                    const SimpleAttributionWidget(
                      source: Text('OpenStreetMap contributors'),
                    ),
                  ],
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  child: _statusPill(
                    active: active,
                    sharing: _myLocation != null,
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: Column(
                    children: [
                      _mapButton(
                        icon: Icons.fit_screen_rounded,
                        tooltip: 'Show full route',
                        onPressed: () => _fitRoute(route, endPoint),
                      ),
                      const SizedBox(height: 8),
                      _mapButton(
                        icon: Icons.my_location,
                        tooltip: 'Go to my location',
                        onPressed: () => _focusMember(_user.uid),
                      ),
                      if (pickupPoint != null) ...[
                        const SizedBox(height: 8),
                        _mapButton(
                          icon: Icons.place_rounded,
                          tooltip: 'Go to pickup point',
                          onPressed: () => _focusPickup(pickupPoint),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          // MEMBER MANAGER (hidden while typing to give chat more room)
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: keyboardOpen
                ? const SizedBox(width: double.infinity)
                : Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.groups_rounded),
                      const SizedBox(width: 8),
                      const Text(
                        'Ride Members',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${members.length}/$maxMembers',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 108,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: members.length,
                      itemBuilder: (context, index) {
                        return _memberCard(
                          members[index],
                          driverId,
                          active,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          // PASSENGER REQUESTS (driver only)
          if (active && _isDriver && !keyboardOpen) _requestsPanel(),

          const Divider(height: 1),

          // CHAT HEADER
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            child: Row(
              children: [
                const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'Ride Chat',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                _roleChip(_isDriver),
              ],
            ),
          ),

          // CHAT MESSAGES
          Expanded(
            flex: 2,
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _messagesStream,
              builder: (context, snapshot) {
                if (snapshot.hasError && !snapshot.hasData) {
                  return _centeredMessage(
                    Icons.cloud_off_outlined,
                    'Unable to load chat.',
                  );
                }

                // Only show the spinner on the very first load.
                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final messages = snapshot.data?.docs ?? [];

                if (messages.isEmpty) {
                  return _centeredMessage(
                    Icons.waving_hand_outlined,
                    'No messages yet. Say hello!',
                  );
                }

                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final doc = messages[index];

                    return KeyedSubtree(
                      key: ValueKey(doc.id),
                      child: _chatBubble(doc.data()),
                    );
                  },
                );
              },
            ),
          ),

          // MESSAGE INPUT
          if (active && isMember)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.send,
                        minLines: 1,
                        maxLines: 3,
                        onSubmitted: (_) => _sendMessage(),
                        decoration: InputDecoration(
                          hintText: 'Write a message...',
                          filled: true,
                          fillColor: scheme.surfaceContainerHighest,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(26),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      tooltip: 'Send',
                      onPressed: _sending ? null : _sendMessage,
                      icon: _sending
                          ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                          : const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            )
          else
            const SafeArea(
              top: false,
              child: SizedBox(height: 4),
            ),
        ],
      ),
    );
  }
}