import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

import '../../models/join_request_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';

part 'ride_screen_ui.dart';

// Breakpoint where the map and the panel sit side by side.
const double _wideBreakpoint = 720;

// Quick replies shown above the chat input.
const List<String> _quickReplies = [
  'On my way',
  "I'm at the pickup point",
  'Running 5 min late',
  'Thanks!',
];

class RideScreen extends StatefulWidget {
  final String rideId;

  const RideScreen({
    super.key,
    required this.rideId,
  });

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen>
    with SingleTickerProviderStateMixin {
  late final _user = context.read<AuthProvider>().userModel!;

  late final DocumentReference<Map<String, dynamic>> _ride =
  RideService().rides.doc(widget.rideId);

  final TextEditingController _messageController = TextEditingController();

  final MapController _mapController = MapController();

  StreamSubscription? _rideSub;
  StreamSubscription? _gpsSub;
  StreamSubscription? _locationSub;
  StreamSubscription? _chatSub;
  StreamSubscription? _requestsSub;
  StreamSubscription? _attendanceSub;

  // Members / Chat tabs. Owned here so we know when the chat is on screen.
  late final TabController _tabs = TabController(length: 2, vsync: this);

  // Unread chat messages while the Chat tab is not showing.
  int _unreadChat = 0;
  bool _chatPrimed = false;

  // Pending join requests seen so far (driver only).
  int? _lastRequestCount;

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
  bool _updatingAttendance = false;

  // Own attendance status ('present' / 'absent' / 'unknown' / null).
  // Used so a carried-over passenger does not share GPS until they confirm.
  String? _myAttendance;
  bool _attendanceLoaded = false;

  // True once GPS sharing has been started for the current active session.
  bool _sharingStarted = false;

  // Automatic destination completion.
  int _destinationArrivalReadings = 0;
  bool _isCompletingAtDestination = false;

  // Width of the panel that holds Members / Chat. Set during build and used to
  // size chat bubbles so they look right on phones, tablets and desktops.
  double _panelWidth = 360;

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _messagesStream =
  _ride
      .collection('messages')
      .orderBy('sentAt', descending: true)
      .limit(100)
      .snapshots();

  late final Stream<List<JoinRequestModel>> _requestsStream = RideService()
      .pendingRequests(widget.rideId, _user.uid)
      .asBroadcastStream();

  late final Stream<QuerySnapshot<Map<String, dynamic>>>
  _notificationsStream = _ride
      .collection('notifications')
      .where('recipientId', isEqualTo: _user.uid)
      .snapshots();

  // Plain references. Each widget that needs live data attaches its OWN
  // listener through [_LiveDoc]; sharing one snapshots() stream between
  // widgets made late listeners (like the profile sheet) wait forever.
  DocumentReference<Map<String, dynamic>> _profileRef(String uid) =>
      FirebaseFirestore.instance.collection('publicProfiles').doc(uid);

  DocumentReference<Map<String, dynamic>> _attendanceRef(String uid) =>
      _ride.collection('attendance').doc(uid);

  bool get _isDriver => _data?['driverId'] == _user.uid;

  List<String> get _memberIds {
    final ids = _data?['memberIds'] as List? ?? [];
    return ids.map((id) => id.toString()).toList();
  }

  @override
  void initState() {
    super.initState();

    _tabs.addListener(() {
      if (_tabs.index == 1 && _unreadChat > 0 && mounted) {
        setState(() => _unreadChat = 0);
      }
    });

    _watchChat();
    _watchMyAttendance();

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
        final wasMember = _memberIds.contains(_user.uid);

        final members = (newData['memberIds'] as List? ?? [])
            .map((id) => id.toString())
            .toList();

        final isMember = members.contains(_user.uid);

        setState(() {
          _data = newData;
          _notice = null;
        });

        if (_isDriver && _requestsSub == null) _watchRequests();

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

        // Members can always SEE the others; publishing their own GPS may
        // still wait for consent (see _startSharingIfAllowed).
        if (_locationSub == null) _watchOtherLocations();
        _startSharingIfAllowed();
      },
      onError: (error) {
        _show('Unable to load ride: $error');
      },
    );
  }

  // ---------------------------------------------------------------------------
  // LOGIC
  // ---------------------------------------------------------------------------

  // WATCH OWN ATTENDANCE - gates GPS sharing for carried-over passengers.
  void _watchMyAttendance() {
    _attendanceSub = _attendanceRef(_user.uid).snapshots().listen(
          (snapshot) {
        if (!mounted) return;

        final status = snapshot.data()?['status']?.toString();

        setState(() {
          _myAttendance = status;
          _attendanceLoaded = true;
        });

        // Passenger just confirmed: start sharing now.
        _startSharingIfAllowed();
      },
      onError: (_) {
        // Not a member (rules deny the read) - nothing to gate.
        if (!mounted) return;
        setState(() => _attendanceLoaded = true);
      },
    );
  }

  // Starts GPS sharing once, if this user is allowed to share.
  // Driver: always. Passenger: not while attendance is still 'unknown'.
  void _startSharingIfAllowed() {
    final data = _data;

    if (data == null ||
        data['active'] != true ||
        !_memberIds.contains(_user.uid) ||
        _sharingStarted) {
      return;
    }

    if (!_isDriver) {
      if (!_attendanceLoaded) return;
      if (_myAttendance == 'unknown') return;
    }

    _sharingStarted = true;
    _shareLocation();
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

          // Only the driver's GPS can complete the ride.
          _checkDestinationArrival(position, point);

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

  // DRIVER ONLY: CHECK WHETHER THE DESTINATION HAS BEEN REACHED.
  void _checkDestinationArrival(
      Position position,
      LatLng currentPoint,
      ) {
    if (!_isDriver ||
        _data?['active'] != true ||
        _isCompletingAtDestination) {
      return;
    }

    final destinationGeo = _data?['end'];

    if (destinationGeo is! GeoPoint) return;

    // Ignore inaccurate GPS readings.
    if (position.accuracy > 25) {
      _destinationArrivalReadings = 0;
      return;
    }

    const distance = Distance();

    final meters = distance.as(
      LengthUnit.Meter,
      currentPoint,
      toLatLng(destinationGeo),
    );

    // Require three consecutive accurate readings within 50 metres.
    if (meters <= 50) {
      _destinationArrivalReadings++;

      debugPrint(
        'RIDE: Destination distance ${meters.toStringAsFixed(1)}m '
            '($_destinationArrivalReadings/3 readings)',
      );

      if (_destinationArrivalReadings >= 3) {
        _completeRideAtDestination();
      }
    } else {
      _destinationArrivalReadings = 0;
    }
  }

  // COMPLETE RIDE AUTOMATICALLY.
  Future<void> _completeRideAtDestination() async {
    if (_isCompletingAtDestination || !_isDriver) return;

    _isCompletingAtDestination = true;

    try {
      await RideService().completeRideAtDestination(
        rideId: widget.rideId,
        driverId: _user.uid,
      );

      // Trip summary lives inside this ride. A failure must not undo the
      // completion, so it is best-effort.
      RideService().writeSummary(widget.rideId).catchError((e) {
        debugPrint('RIDE: summary failed: $e');
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Destination reached! Ride completed.'),
        ),
      );
    } catch (error) {
      _isCompletingAtDestination = false;
      _destinationArrivalReadings = 0;

      _show('Unable to complete ride: $error');
    }
  }

  void _stopLocationSharing() {
    _gpsSub?.cancel();
    _gpsSub = null;

    _locationSub?.cancel();
    _locationSub = null;

    _sharingStarted = false;

    if (mounted) {
      setState(() {
        _others = {};
        _myLocation = null;
      });
    }
  }

  // NEW CHAT MESSAGE - unread badge on the Chat tab + a quick heads-up.
  void _watchChat() {
    _chatSub = _ride
        .collection('messages')
        .orderBy('sentAt', descending: true)
        .limit(1)
        .snapshots()
        .listen(
          (snapshot) {
        if (!mounted) return;

        // The first snapshot is just the existing latest message.
        if (!_chatPrimed) {
          _chatPrimed = true;
          return;
        }

        for (final change in snapshot.docChanges) {
          if (change.type != DocumentChangeType.added) continue;

          final message = change.doc.data();
          if (message == null || message['senderId'] == _user.uid) continue;
          if (!_memberIds.contains(_user.uid)) continue;

          // Chat is already on screen: nothing to announce.
          if (_tabs.index == 1) continue;

          HapticFeedback.lightImpact();
          setState(() => _unreadChat++);

          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 4),
                content: Text(
                  '${message['name'] ?? 'Member'}: ${message['text'] ?? ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                action: SnackBarAction(
                  label: 'View',
                  onPressed: () => _tabs.animateTo(1),
                ),
              ),
            );
        }
      },
      onError: (_) {},
    );
  }

  // NEW JOIN REQUEST - driver only.
  void _watchRequests() {
    _requestsSub = _requestsStream.listen(
          (requests) {
        if (!mounted || !_isDriver) return;

        final previous = _lastRequestCount;
        _lastRequestCount = requests.length;

        // First emission is the existing backlog; only announce increases.
        if (previous == null || requests.length <= previous) return;

        final added = requests.length - previous;

        HapticFeedback.mediumImpact();

        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text(
                added == 1
                    ? 'New ride request. Review it below.'
                    : '$added new ride requests. Review them below.',
              ),
            ),
          );
      },
      onError: (_) {},
    );
  }

  void _show(String message) {
    if (!mounted) return;
    setState(() => _notice = message);
  }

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
    if (_isDriver ||
        _updatingAttendance ||
        (status != 'present' && status != 'absent')) {
      return;
    }

    setState(() => _updatingAttendance = true);

    try {
      final attendanceRef = _ride.collection('attendance').doc(_user.uid);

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

        transaction.set(
          attendanceRef,
          {
            'status': status,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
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
    } finally {
      if (mounted) {
        setState(() => _updatingAttendance = false);
      }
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
        content: Text('Remove $name from this ride?'),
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
      _stopLocationSharing();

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

  // DRIVER ONLY: NOTIFY PASSENGERS WHEN NEAR PICKUP.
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

  // Moves the map to a fixed point (pickup or destination).
  void _focusPoint(LatLng point) {
    HapticFeedback.selectionClick();
    _mapController.move(point, 16);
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

  // One-tap canned message.
  void _sendQuickReply(String text) {
    HapticFeedback.selectionClick();
    _messageController.text = text;
    _sendMessage();
  }

  // MANUALLY END RIDE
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

      // Best-effort trip summary.
      RideService().writeSummary(widget.rideId).catchError((e) {
        debugPrint('RIDE: summary failed: $e');
      });
    } catch (error) {
      _show('Unable to end ride: $error');
    } finally {
      if (mounted) {
        setState(() => _endingRide = false);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // DEBUG TOOLS (visible in debug builds only, driver only)
  // ---------------------------------------------------------------------------

  void _debugToast(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(message),
      ),
    );
  }

  // Pretends the destination was reached. Runs the same path as real GPS
  // arrival: ride completed + summary written.
  Future<void> _debugCompleteRide() async {
    if (!_isDriver || _data?['active'] != true) {
      _show('Ride is not active.');
      return;
    }

    await _completeRideAtDestination();
  }

  // Re-creates the summary of a finished ride (to test the summary card).
  Future<void> _debugRegenerateSummary() async {
    if (!_isDriver || _data?['active'] == true) {
      _show('Finish the ride first.');
      return;
    }

    try {
      await RideService().writeSummary(widget.rideId);
      _debugToast('Summary regenerated.');
    } catch (e) {
      _show('Summary failed: $e');
    }
  }

  // Sends "driver is near pickup" to every passenger.
  Future<void> _debugPickupNearby() async {
    if (!_isDriver || _data?['active'] != true) {
      _show('Ride is not active.');
      return;
    }

    final passengers = _memberIds.where((id) => id != _user.uid).toList();

    if (passengers.isEmpty) {
      _show('No passengers in this ride yet.');
      return;
    }

    try {
      for (final uid in passengers) {
        await RideService().sendPickupNearby(
          rideId: widget.rideId,
          driverId: _user.uid,
          passengerId: uid,
          meters: 300,
        );
      }

      _debugToast('Pickup-nearby sent to ${passengers.length} passenger(s).');
    } catch (e) {
      _show('Pickup notification failed: $e');
    }
  }

  // Sends a test "driver reached pickup" notification to every passenger.
  Future<void> _debugPickupArrived() async {
    if (!_isDriver || _data?['active'] != true) {
      _show('Ride is not active.');
      return;
    }

    final passengers = _memberIds.where((id) => id != _user.uid).toList();

    if (passengers.isEmpty) {
      _show('No passengers in this ride yet.');
      return;
    }

    try {
      for (final uid in passengers) {
        await RideService().sendPickupArrived(
          rideId: widget.rideId,
          driverId: _user.uid,
          passengerId: uid,
        );
      }

      _debugToast(
        'Driver reached pickup notification sent to ${passengers.length} passenger(s).',
      );
    } catch (e) {
      _show('Pickup arrival notification failed: $e');
    }
  }


  // Posts a test chat message.
  Future<void> _debugTestMessage() async {
    if (_data?['active'] != true) {
      _show('Ride is not active.');
      return;
    }

    try {
      await _ride.collection('messages').add({
        'senderId': _user.uid,
        'name': _user.displayName,
        'text': 'Test message ${DateTime.now().second}',
        'sentAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _show('Test message failed: $e');
    }
  }

  @override
  void dispose() {
    _rideSub?.cancel();
    _gpsSub?.cancel();
    _locationSub?.cancel();
    _chatSub?.cancel();
    _requestsSub?.cancel();
    _attendanceSub?.cancel();
    _tabs.dispose();
    _messageController.dispose();

    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // CREATE RETURN RIDE (new ride, same group, fresh chat)
  // ---------------------------------------------------------------------------

  void _createReturnRide() {
    if (!_isDriver || _data == null) return;

    final data = _data!;

    if (data['active'] == true || data['status'] != 'completed') {
      _show('Return ride is available after completing the ride.');
      return;
    }

    if (data['nextRideId'] != null) {
      _show('A follow-up ride already exists.');
      return;
    }

    final originalStart = data['start'];
    final originalEnd = data['end'];

    if (originalStart is! GeoPoint || originalEnd is! GeoPoint) {
      _show('Original ride locations are unavailable.');
      return;
    }

    final originalTitle = data['title']?.toString() ?? 'Ride';

    context.push(
      '/create-ride',
      extra: {
        'name': 'Return: $originalTitle',

        // Reverse the original route.
        'start': originalEnd,
        'end': originalStart,

        // New pickup defaults to the new starting location.
        'pickup': originalEnd,

        'mode': 'reuse',

        // Links the new ride to this one and offers to keep the passengers.
        'previousRideId': widget.rideId,
        'carryOverCount': _memberIds.where((id) => id != _user.uid).length,
      },
    );
  }

  // ---------------------------------------------------------------------------
  // SUMMARY CARD (finished rides)
  // ---------------------------------------------------------------------------

  Widget _summaryCard(String? nextRideId) {
    final scheme = Theme.of(context).colorScheme;

    return _LiveDoc(
      ref: _ride.collection('summary').doc('main'),
      builder: (context, snap) {
        final s = snap.data?.data();
        final canOpenNext =
            nextRideId != null && _memberIds.contains(_user.uid);

        if (s == null && !canOpenNext) return const SizedBox.shrink();

        Widget stat(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(right: 14, bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: scheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(text, style: const TextStyle(fontSize: 12.5)),
            ],
          ),
        );

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          color: scheme.surfaceContainerLow,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s != null)
                Wrap(
                  children: [
                    stat(Icons.route_outlined, '${s['distanceKm'] ?? 0} km'),
                    if (s['durationMinutes'] != null)
                      stat(
                        Icons.timer_outlined,
                        '${s['durationMinutes']} min',
                      ),
                    stat(
                      Icons.check_circle_outline,
                      '${s['presentCount'] ?? 0} present',
                    ),
                    stat(
                      Icons.cancel_outlined,
                      '${s['absentCount'] ?? 0} absent',
                    ),
                    stat(
                      Icons.chat_bubble_outline,
                      '${s['messageCount'] ?? 0} messages',
                    ),
                  ],
                ),
              if (canOpenNext)
                TextButton.icon(
                  onPressed: () => context.push('/ride/$nextRideId'),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: const Text('Open next ride'),
                ),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // APP BAR MENU (End / Leave + debug tools)
  // ---------------------------------------------------------------------------

  Widget _appBarMenu(ColorScheme scheme, bool active) {
    final showDebug = kDebugMode && _isDriver;

    return PopupMenuButton<String>(
      tooltip: 'More',
      onSelected: (value) {
        if (value == 'end') _endRide();
        if (value == 'leave') _leaveRide();
        if (value == 'dbg_complete') _debugCompleteRide();
        if (value == 'dbg_summary') _debugRegenerateSummary();
        if (value == 'dbg_pickup') _debugPickupNearby();
        if (value == 'dbg_pickup_arrived') _debugPickupArrived();
        if (value == 'dbg_message') _debugTestMessage();

      },
      itemBuilder: (context) => [
        if (active)
          PopupMenuItem<String>(
            value: _isDriver ? 'end' : 'leave',
            child: Row(
              children: [
                Icon(
                  _isDriver
                      ? Icons.stop_circle_outlined
                      : Icons.logout_rounded,
                  color: scheme.error,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Text(
                  _isDriver ? 'End ride' : 'Leave ride',
                  style: TextStyle(color: scheme.error),
                ),
              ],
            ),
          ),
        if (showDebug) ...[
          if (active) const PopupMenuDivider(),
          const PopupMenuItem<String>(
            enabled: false,
            height: 28,
            child: Text(
              'TEST TOOLS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          if (active) ...const [
            PopupMenuItem<String>(
              value: 'dbg_complete',
              child: Text('Complete ride (simulate arrival)'),
            ),
            PopupMenuItem<String>(
              value: 'dbg_pickup',
              child: Text('Send "pickup nearby"'),
            ),
            PopupMenuItem<String>(
              value: 'dbg_pickup_arrived',
              child: Text('Test "driver reached pickup"'),
            ),
            PopupMenuItem<String>(
              value: 'dbg_message',
              child: Text('Send test chat message'),
            ),
          ],
          if (!active)
            const PopupMenuItem<String>(
              value: 'dbg_summary',
              child: Text('Regenerate summary'),
            ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------------------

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
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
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
        ),
      );
    }

    final active = data['active'] == true;

    final rideStatus = data['status']?.toString() ?? 'ended';
    final isCompleted = !active && rideStatus == 'completed';

    final members = _memberIds;
    final driverId = data['driverId']?.toString() ?? '';

    final maxMembers = (data['maxMembers'] as num?)?.toInt() ?? 4;

    final nextRideId = data['nextRideId']?.toString();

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
    final busyWithMenuAction = _endingRide || _leavingRide;

    // Menu shows for active rides, and (debug builds) for the driver of any
    // ride so the test tools are reachable after completion too.
    final showMenu = active || (kDebugMode && _isDriver);

    // Carried-over passenger who has not confirmed yet.
    final needsConfirmation =
        active && isMember && !_isDriver && _myAttendance == 'unknown';

    final mapWidget = _mapView(
      route: route,
      endPoint: endPoint,
      pickupPoint: pickupPoint,
      markers: markers,
      active: active,
      isCompleted: isCompleted,
    );

    // Keep large accessibility font sizes from breaking the layout.
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 0.9,
      maxScaleFactor: 1.3,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          centerTitle: false,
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
                    : isCompleted
                    ? 'Ride completed'
                    : 'Ride ended',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
            // End / Leave live in an overflow menu so they can't be tapped
            // by accident. Both still ask for confirmation.
            if (showMenu)
              busyWithMenuAction
                  ? _appBarSpinner()
                  : _appBarMenu(scheme, active),
          ],
        ),
        // Side insets matter in landscape (notches / rounded corners).
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              if (!active)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  color: scheme.surfaceContainerHighest,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isCompleted
                                ? Icons.check_circle_outline
                                : Icons.info_outline,
                            size: 20,
                            color: isCompleted
                                ? Colors.green
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isCompleted
                                  ? 'Destination reached. This ride is completed.'
                                  : 'This ride has been manually ended.',
                            ),
                          ),
                        ],
                      ),

                      // Only the driver can create a return ride, only after
                      // automatic destination completion, and only once.
                      if (isCompleted && _isDriver && nextRideId == null) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _createReturnRide,
                            icon: const Icon(Icons.swap_horiz_rounded),
                            label: const Text('Create Return Ride'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF526FD1),
                              foregroundColor: Colors.white,
                              padding:
                              const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              // Trip summary + link to the follow-up ride.
              if (!active) _summaryCard(nextRideId),

              // Carried-over passenger: confirm before sharing GPS.
              if (needsConfirmation)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  color: scheme.tertiaryContainer.withValues(alpha: 0.6),
                  child: Row(
                    children: [
                      const Icon(Icons.how_to_reg_rounded, size: 20),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'You were added from the previous ride. '
                              'Confirm to start sharing your location.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _updatingAttendance
                            ? null
                            : () => _setMyAttendance('present'),
                        child: const Text("I'm coming"),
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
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
                      if (active) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: (seatsLeft == 0
                                ? scheme.error
                                : Colors.green)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            seatsLeft == 0
                                ? 'Full'
                                : '$seatsLeft seat${seatsLeft == 1 ? '' : 's'} left',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: seatsLeft == 0
                                  ? scheme.error
                                  : Colors.green,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              // MAIN AREA - adapts to whatever space it is given.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth;
                    final h = box.maxHeight;
                    final wide = w >= _wideBreakpoint;

                    // WIDE (tablet, desktop, phone landscape):
                    // map on the left, panel on the right.
                    if (wide) {
                      final panelW = (w * 0.36).clamp(340.0, 480.0);
                      _panelWidth = panelW;

                      return Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding:
                              const EdgeInsets.fromLTRB(12, 8, 6, 12),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(22),
                                child: mapWidget,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: panelW,
                            child: Padding(
                              padding:
                              const EdgeInsets.fromLTRB(6, 8, 12, 12),
                              child: _panel(
                                members: members,
                                driverId: driverId,
                                active: active,
                                isMember: isMember,
                                maxMembers: maxMembers,
                                keyboardOpen: keyboardOpen,
                                wide: true,
                              ),
                            ),
                          ),
                        ],
                      );
                    }

                    // NARROW (portrait phones, split-screen):
                    // map on top, panel below.
                    _panelWidth = w;

                    final fraction = keyboardOpen ? 0.2 : 0.42;
                    final mapH = math.min(
                      h * 0.6,
                      math.max(120.0, h * fraction),
                    );

                    return Column(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                          height: mapH,
                          width: double.infinity,
                          child: mapWidget,
                        ),
                        Expanded(
                          child: _panel(
                            members: members,
                            driverId: driverId,
                            active: active,
                            isMember: isMember,
                            maxMembers: maxMembers,
                            keyboardOpen: keyboardOpen,
                            wide: false,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}