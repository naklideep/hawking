import 'dart:async';


import '../../services/user_search_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'pickup_point_picker_screen.dart';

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

  final TextEditingController _messageController =
  TextEditingController();

  final MapController _mapController = MapController();

  StreamSubscription? _rideSub;
  StreamSubscription? _gpsSub;
  StreamSubscription? _locationSub;
  StreamSubscription? _pickupsSub;

  final Map<String, Map<String, dynamic>> _pickupPoints = {};
  final Set<String> _proximityChecksInProgress = {};

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _notificationsStream =
  _ride.collection('notifications')
      .where('recipientId', isEqualTo: _user.uid)
      .snapshots();

  Map<String, dynamic>? _data;
  Map<String, Map<String, dynamic>> _others = {};

  LatLng? _myLocation;
  final UserSearchService _userSearchService = UserSearchService();

  final TextEditingController _userSearchController =
  TextEditingController();

  bool _searchingUsers = false;
  bool _sendingInvite = false;

  List<Map<String, dynamic>> _searchResults = [];
  String? _searchError;
  String? _notice;
  Future<void> _choosePickupPoint() async {
    if (_isDriver || _data?['active'] != true) return;

    final pickupRef = _ride.collection('pickups').doc(_user.uid);

    try {
      final existing = await pickupRef.get();
      LatLng? initialPoint;
      final savedPoint = existing.data()?['point'];

      if (savedPoint is GeoPoint) {
        initialPoint = toLatLng(savedPoint);
      }

      if (!mounted) return;

      final selectedPoint = await Navigator.push<LatLng>(
        context,
        MaterialPageRoute(
          builder: (_) => PickupPointPickerScreen(
            initialPoint: initialPoint,
          ),
        ),
      );

      if (selectedPoint == null || !mounted) return;

      final rideSnapshot = await _ride.get();
      final rideData = rideSnapshot.data();
      final members = (rideData?['memberIds'] as List? ?? [])
          .map((id) => id.toString())
          .toList();

      if (rideData?['active'] != true ||
          !members.contains(_user.uid)) {
        throw Exception('You are no longer a member of this ride.');
      }

      final driverId = rideData?['driverId']?.toString();
      if (driverId == null || driverId.isEmpty) {
        throw Exception('Ride driver information is missing.');
      }

      await pickupRef.set({
        'point': toGeo(selectedPoint),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final savedPickup = await pickupRef.get();
      final updatedAt = savedPickup.data()?['updatedAt'];
      if (updatedAt is! Timestamp) {
        _show('Pickup saved, but its version could not be verified.');
        return;
      }

      final start = rideData?['start'];
      final end = rideData?['end'];
      if (start is! GeoPoint || end is! GeoPoint) {
        _show('Pickup saved. Route information is unavailable.');
        return;
      }

      final rideService = RideService();
      final route = await rideService.fetchRoute(
        toLatLng(start),
        toLatLng(end),
      );

      if (route == null || route.length < 2) {
        _show('Pickup saved. Unable to calculate the road route.');
        return;
      }

      final distanceMeters = distanceToRouteMeters(selectedPoint, route);
      if (!distanceMeters.isFinite) {
        _show('Pickup saved. Unable to check route distance.');
        return;
      }

      if (distanceMeters > 500) {
        await rideService.createPickupNotification(
          rideId: widget.rideId,
          type: 'pickup_off_route',
          recipientId: driverId,
          senderId: _user.uid,
          passengerId: _user.uid,
          message: 'Passenger pickup point is '
              '${distanceMeters.round()} metres away from the planned route.',
          distanceMeters: distanceMeters,
          pickupVersion: updatedAt.millisecondsSinceEpoch,
        );

        _show('Pickup saved. Driver notified: '
            '${distanceMeters.round()}m from the route.');
      } else {
        _show('Pickup saved! Your point is within 500m of the route.');
      }
    } catch (e) {
      _show('Unable to save or check pickup point: $e');
    }
  }
// SEARCH REGISTERED USERS
  Future<void> _searchRegisteredUsers(String query) async {
    if (query.trim().isEmpty) {
      if (!mounted) return;

      setState(() {
        _searchResults = [];
        _searchError = null;
      });
      return;
    }

    setState(() {
      _searchingUsers = true;
      _searchError = null;
    });

    try {
      final users = await _userSearchService.searchUsers(
        query: query,
        currentUserId: _user.uid,
      );

      if (!mounted) return;

      setState(() {
        _searchResults = users;
        _searchingUsers = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _searchError = error.toString();
        _searchingUsers = false;
      });
    }
  }

// SEND INVITATION TO A REGISTERED USER

  Future<void> _sendUserInvitation(
      Map<String, dynamic> user,
      ) async {
    if (!_isDriver || _data?['active'] != true) return;

    final recipientId = user['uid']?.toString();

    if (recipientId == null || recipientId.isEmpty) {
      _show('Invalid user.');
      return;
    }

    if (_memberIds.contains(recipientId)) {
      _show('This user is already a ride member.');
      return;
    }

    final maxMembers =
        (_data?['maxMembers'] as num?)?.toInt() ?? 4;

    if (_memberIds.length >= maxMembers) {
      _show('This ride is already full.');
      return;
    }

    setState(() => _sendingInvite = true);

    try {
      await RideService().sendInvitation(
        rideId: widget.rideId,
        driverId: _user.uid,
        driverName: _user.displayName ?? 'Driver',
        recipientId: recipientId,
        recipientName:
        user['displayName']?.toString() ?? 'Passenger',
      );

      if (!mounted) return;

      Navigator.of(context).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Invitation sent to '
                '${user['displayName'] ?? 'user'}!',
          ),
        ),
      );
    } catch (error) {
      _show('Unable to send invitation: $error');
    } finally {
      if (mounted) {
        setState(() => _sendingInvite = false);
      }
    }
  }


// OPEN REGISTERED USER SEARCH
  void _openUserSearch() {
    if (!_isDriver || _data?['active'] != true) return;

    _userSearchController.clear();
    _searchResults = [];
    _searchError = null;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, dialogSetState) {
            return AlertDialog(
              title: const Text('Invite registered users'),
              content: SizedBox(
                width: 400,
                height: 380,
                child: Column(
                  children: [
                    TextField(
                      controller: _userSearchController,
                      autofocus: true,
                      onChanged: (value) async {
                        dialogSetState(() {});
                        await _searchRegisteredUsers(value);
                        if (mounted) dialogSetState(() {});
                      },
                      decoration: InputDecoration(
                        hintText: 'Search name or username',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: IconButton(
                          onPressed: () {
                            _userSearchController.clear();
                            setState(() {
                              _searchResults = [];
                              _searchError = null;
                            });
                            dialogSetState(() {});
                          },
                          icon: const Icon(Icons.close),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: _searchingUsers
                          ? const Center(
                        child: CircularProgressIndicator(),
                      )
                          : _searchError != null
                          ? Center(
                        child: Text(_searchError!),
                      )
                          : _userSearchController.text
                          .trim()
                          .isEmpty
                          ? const Center(
                        child: Text(
                          'Search by name or username.',
                        ),
                      )
                          : _searchResults.isEmpty
                          ? const Center(
                        child: Text(
                          'No registered users found.',
                        ),
                      )
                          : ListView.builder(
                        itemCount: _searchResults.length,
                        itemBuilder: (context, index) {
                          final user =
                          _searchResults[index];

                          final name =
                              user['displayName']
                                  ?.toString() ??
                                  'User';

                          final username =
                              user['username']
                                  ?.toString() ??
                                  '';

                          final photoURL =
                          user['photoURL']
                              ?.toString();

                          final alreadyMember =
                          _memberIds.contains(
                            user['uid'],
                          );

                          return ListTile(
                            contentPadding:
                            EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundImage:
                              photoURL != null &&
                                  photoURL.isNotEmpty
                                  ? NetworkImage(
                                photoURL,
                              )
                                  : null,
                              child: photoURL == null ||
                                  photoURL.isEmpty
                                  ? const Icon(
                                Icons.person,
                              )
                                  : null,
                            ),
                            title: Text(
                              name,
                              maxLines: 1,
                              overflow:
                              TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '@$username',
                            ),
                            trailing: alreadyMember
                                ? const Text('Member')
                                : FilledButton(
                              onPressed:
                              _sendingInvite
                                  ? null
                                  : () =>
                                  _sendUserInvitation(
                                    user,
                                  ),
                              child: const Text(
                                'Invite',
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }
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

        final members =
        (newData['memberIds'] as List? ?? [])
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
          _stopWatchingPickupPoints();
          return;
        }

        if (!wasActive) {
          _watchOtherLocations();
          _shareLocation();
        }

        // ALL RIDE MEMBERS WATCH SHARED PICKUP POINTS
        if (_pickupsSub == null) {
          _watchPickupPoints();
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
              if (doc.id != _user.uid)
                doc.id: doc.data(),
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
      final serviceEnabled =
      await Geolocator.isLocationServiceEnabled();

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

          if (_isDriver) {
            _checkPickupProximity(point);
          }

          try {
            // Existing Firestore live-location update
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

  // DRIVER: WATCH PASSENGERS' SAVED PICKUP POINTS.
// ALL RIDE MEMBERS: WATCH EVERYONE'S PICKUP POINTS.
  void _watchPickupPoints() {
    if (_pickupsSub != null) return;

    debugPrint('PICKUP LISTENER STARTED');
    debugPrint('Current user: ${_user.uid}');
    debugPrint('Ride ID: ${widget.rideId}');
    debugPrint('Is driver: $_isDriver');
    debugPrint('Ride members: $_memberIds');

    _pickupsSub = _ride.collection('pickups').snapshots().listen(
          (snapshot) {
        if (!mounted) return;

        debugPrint('========== PICKUP SNAPSHOT ==========');
        debugPrint('Pickup documents: ${snapshot.docs.length}');

        for (final doc in snapshot.docs) {
          debugPrint('Pickup ID: ${doc.id}');
          debugPrint('Pickup data: ${doc.data()}');
          debugPrint('Point type: ${doc.data()['point'].runtimeType}');
        }

        debugPrint('=====================================');

        setState(() {
          _pickupPoints
            ..clear()
            ..addEntries(
              snapshot.docs.map(
                    (doc) => MapEntry(doc.id, doc.data()),
              ),
            );
        });

        if (_isDriver && _myLocation != null) {
          _checkPickupProximity(_myLocation!);
        }
      },
      onError: (error) {
        debugPrint('PICKUP LISTENER ERROR: $error');
        _show('Pickup listener error: $error');
      },
    );
  }

  void _stopWatchingPickupPoints() {
    _pickupsSub?.cancel();
    _pickupsSub = null;
    _pickupPoints.clear();
    _proximityChecksInProgress.clear();
  }

  // DRIVER: CREATE ONE ALERT WHEN WITHIN 100 METRES OF A PICKUP.
  Future<void> _checkPickupProximity(LatLng driverLocation) async {
    if (!_isDriver || _data?['active'] != true) return;

    for (final entry in _pickupPoints.entries) {
      final passengerId = entry.key;
      final pickup = entry.value;
      final geo = pickup['point'];
      final updatedAt = pickup['updatedAt'];

      if (passengerId == _user.uid ||
          geo is! GeoPoint ||
          updatedAt is! Timestamp ||
          _proximityChecksInProgress.contains(passengerId)) {
        continue;
      }

      final pickupPoint = toLatLng(geo);
      final distanceMeters = Geolocator.distanceBetween(
        driverLocation.latitude,
        driverLocation.longitude,
        pickupPoint.latitude,
        pickupPoint.longitude,
      );

      if (distanceMeters > 100) continue;

      _proximityChecksInProgress.add(passengerId);
      try {
        await RideService().createPickupNotification(
          rideId: widget.rideId,
          type: 'pickup_nearby',
          recipientId: passengerId,
          senderId: _user.uid,
          passengerId: passengerId,
          message: 'Your driver is within 100 metres of your pickup point.',
          distanceMeters: distanceMeters,
          pickupVersion: updatedAt.millisecondsSinceEpoch,
        );
      } catch (error) {
        debugPrint('Pickup proximity notification failed: $error');
      } finally {
        _proximityChecksInProgress.remove(passengerId);
      }
    }
  }

// TEMPORARY FIRESTORE CONNECTION TEST
  Future<void> _testNotificationConnection() async {
    try {
      debugPrint('Testing notifications...');
      debugPrint('Current user: ${_user.uid}');
      debugPrint('Ride ID: ${widget.rideId}');

      final result = await _ride
          .collection('notifications')
          .where('recipientId', isEqualTo: _user.uid)
          .get()
          .timeout(const Duration(seconds: 15));

      debugPrint('SUCCESS: Notifications connected');
      debugPrint('Documents found: ${result.docs.length}');

      for (final doc in result.docs) {
        debugPrint('Notification: ${doc.data()}');
      }
    } catch (e, stackTrace) {
      debugPrint('NOTIFICATION ERROR: $e');
      debugPrint('$stackTrace');
    }
  }


  Future<void> _openNotifications() async {
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.65,
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _notificationsStream,
              builder: (context, snapshot) {
                // TEMPORARY NOTIFICATION STREAM DIAGNOSTICS
                debugPrint('========== NOTIFICATION STREAM ==========');
                debugPrint('Connection: ${snapshot.connectionState}');
                debugPrint('Has data: ${snapshot.hasData}');
                debugPrint('Has error: ${snapshot.hasError}');
                debugPrint('Error: ${snapshot.error}');
                debugPrint('Documents: ${snapshot.data?.docs.length}');
                debugPrint('=========================================');

                if (snapshot.hasError) {
                  debugPrint(
                    'NOTIFICATION STREAM ERROR: ${snapshot.error}',
                  );

                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cloud_off,
                            size: 42,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Unable to load notifications',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            snapshot.error.toString(),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }

                if (snapshot.connectionState ==
                    ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Connecting to notifications...'),
                      ],
                    ),
                  );
                }

                if (!snapshot.hasData) {
                  return const Center(
                    child: Text('Waiting for notification data...'),
                  );
                }

                final docs = [...snapshot.data!.docs];

                docs.sort((a, b) {
                  final aTime = a.data()['createdAt'];
                  final bTime = b.data()['createdAt'];

                  final aDate =
                  aTime is Timestamp ? aTime : Timestamp(0, 0);
                  final bDate =
                  bTime is Timestamp ? bTime : Timestamp(0, 0);

                  return bDate.compareTo(aDate);
                });

                if (docs.isEmpty) {
                  return const Center(
                    child: Text('No notifications yet.'),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) =>
                  const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data();

                    final isRead = data['read'] == true;
                    final type = data['type']?.toString();

                    final title = type == 'pickup_nearby'
                        ? 'Driver nearby'
                        : type == 'pickup_off_route'
                        ? 'Pickup is off route'
                        : 'Ride notification';

                    return ListTile(
                      leading: CircleAvatar(
                        child: Icon(
                          type == 'pickup_nearby'
                              ? Icons.near_me
                              : Icons.route,
                        ),
                      ),
                      title: Text(title),
                      subtitle: Text(
                        data['message']?.toString() ?? '',
                      ),
                      trailing: isRead
                          ? const Icon(Icons.done, size: 18)
                          : const Icon(Icons.circle, size: 10),
                      onTap: isRead
                          ? null
                          : () async {
                        try {
                          await doc.reference.update({
                            'read': true,
                          });
                        } catch (error) {
                          debugPrint(
                            'MARK READ ERROR: $error',
                          );

                          if (mounted) {
                            _show(
                              'Unable to mark notification read: $error',
                            );
                          }
                        }
                      },
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }


  void _stopLocationSharing() {
    _gpsSub?.cancel();
    _gpsSub = null;

    _locationSub?.cancel();
    _locationSub = null;
    _stopWatchingPickupPoints();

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

  // INVITE MEMBERS
  Future<void> _invite() async {
    final link = RideService().getInviteLink(widget.rideId);

    try {
      await Clipboard.setData(ClipboardData(text: link));

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Invitation link copied!'),
        ),
      );

      await SharePlus.instance.share(
        ShareParams(
          text: 'Join my ride!\n\n$link\n\n'
              'Or enter this ride code: ${widget.rideId}',
        ),
      );
    } catch (error) {
      _show('Unable to share invitation: $error');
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
      await _ride.update({
        'memberIds': FieldValue.arrayRemove([uid]),
      });

      // Remove the passenger's last known location.
      await _ride.collection('locations').doc(uid).delete();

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
      await _ride.update({
        'memberIds': FieldValue.arrayRemove([_user.uid]),
      });

      await _ride.collection('locations').doc(_user.uid).delete();

      _stopLocationSharing();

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

  // MEMBER CARD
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

    if (timestamp is Timestamp) {
      updatedAt = timestamp.toDate();
    }

    final isLive = isMe
        ? _myLocation != null
        : geo is GeoPoint &&
        updatedAt != null &&
        DateTime.now().difference(updatedAt).inSeconds < 60;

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
              side: BorderSide(
                color: isMe
                    ? scheme.primary
                    : scheme.outlineVariant,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _focusMember(uid),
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
                            CircleAvatar(
                              radius: 21,
                              backgroundImage: hasPhoto
                                  ? NetworkImage(photoURL)
                                  : null,
                              child: hasPhoto
                                  ? null
                                  : const Icon(Icons.person),
                            ),
                            Positioned(
                              right: -1,
                              bottom: -1,
                              child: Container(
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                  color: isLive
                                      ? Colors.green
                                      : Colors.grey,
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
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                            CrossAxisAlignment.start,
                            children: [
                              Text(
                                isMe ? '$name (You)' : name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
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
                            width: 30,
                            height: 30,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: 'Remove passenger',
                              onPressed: () => _removeMember(uid, name),
                              icon: Icon(
                                Icons.person_remove_alt_1,
                                size: 19,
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
                        Text(
                          isLive ? 'Live' : 'Offline',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isLive
                                ? Colors.green.shade700
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        if (!isMe) ...[
                          const SizedBox(width: 4),
                          Icon(
                            Icons.my_location,
                            size: 14,
                            color: isLive
                                ? scheme.primary
                                : scheme.outline,
                          ),
                        ],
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
  }

  Marker _marker(
      LatLng point,
      IconData icon,
      Color color,
      String label,
      ) {
    return Marker(
      point: point,
      width: 110,
      height: 70,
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
                  offset: Offset(0, 1),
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
    _pickupsSub?.cancel();
    _messageController.dispose();
    _userSearchController.dispose();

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

    final endPoint = data['end'] is GeoPoint
        ? toLatLng(data['end'] as GeoPoint)
        : null;

    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

    final markers = <Marker>[// SHARED PICKUP POINTS
      for (final entry in _pickupPoints.entries)
        if (entry.value['point'] is GeoPoint)
          _marker(
            toLatLng(entry.value['point'] as GeoPoint),
            Icons.location_on,
            Colors.teal,
            entry.key == _user.uid
                ? 'Your Pickup'
                : 'Pickup ${entry.key.length > 5 ? entry.key.substring(0, 5) : entry.key}',
          ),
      if (endPoint != null)
        _marker(
          endPoint,
          Icons.flag,
          Colors.red,
          'Destination',
        ),

      for (final entry in _others.entries)
        if (entry.value['point'] is GeoPoint)
          _marker(
            toLatLng(entry.value['point'] as GeoPoint),
            entry.key == driverId
                ? Icons.directions_car
                : Icons.person_pin_circle,
            entry.key == driverId
                ? Colors.deepPurple
                : Colors.deepOrange,
            entry.value['name']?.toString() ?? 'Member',
          ),

      if (_myLocation != null)
        _marker(
          _myLocation!,
          Icons.my_location,
          Colors.blue,
          'You',
        ),
    ];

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
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _notificationsStream,
            builder: (context, snapshot) {
              final unread = snapshot.data?.docs
                  .where((doc) => doc.data()['read'] != true)
                  .length ??
                  0;
              return IconButton(
                tooltip: 'Notifications',
                onPressed: _openNotifications,
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text(unread > 99 ? '99+' : '$unread'),
                  child: const Icon(Icons.notifications_outlined),
                ),
              );
            },
          ),
          if (active && _isDriver)
            IconButton(
              tooltip: 'Invite passengers',
              onPressed: _openUserSearch,
              icon: const Icon(Icons.share),
            ),

          if (active && _isDriver)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: scheme.error,
                  backgroundColor:
                  scheme.errorContainer.withValues(alpha: 0.5),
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
                  backgroundColor:
                  scheme.errorContainer.withValues(alpha: 0.5),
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
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(0),
                ),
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
                      const Spacer(),
                      if (active && _isDriver)
                        TextButton.icon(
                          onPressed: _openUserSearch,
                          icon: const Icon(
                            Icons.person_add_alt_1,
                            size: 18,
                          ),
                          label: const Text('Invite'),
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
                  if (active && !_isDriver) ...[
                    const SizedBox(height: 10),

                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _choosePickupPoint,
                        icon: const Icon(Icons.location_on_outlined),
                        label: const Text('Set Pickup Point'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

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
            child: StreamBuilder<
                QuerySnapshot<Map<String, dynamic>>>(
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
          if (active && members.contains(_user.uid))
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        textCapitalization:
                        TextCapitalization.sentences,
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