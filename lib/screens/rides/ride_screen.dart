
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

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

  Map<String, dynamic>? _data;
  Map<String, Map<String, dynamic>> _others = {};

  LatLng? _myLocation;

  String? _notice;

  bool _startingLocation = false;
  bool _sending = false;
  bool _endingRide = false;
  bool _leavingRide = false;
  bool _removed = false;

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

    _mapController.move(point, 16);
  }

  // INVITE MEMBERS
  Future<void> _invite() async {
    final link = RideService().getInviteLink(widget.rideId);

    try {
      await Clipboard.setData(ClipboardData(text: link));

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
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
        SnackBar(content: Text('$name removed from ride.')),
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
      stream: FirebaseFirestore.instance
          .collection('publicProfiles')
          .doc(uid)
          .snapshots(),
      builder: (context, snapshot) {
        final profile = snapshot.data?.data();

        final name = profile?['displayName']?.toString() ??
            (isMe ? _user.displayName : 'Member');

        final username = profile?['username']?.toString() ?? '';

        final photoURL = profile?['photoURL']?.toString();

        return Container(
          width: 170,
          margin: const EdgeInsets.only(right: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isMe
                  ? Theme.of(context).colorScheme.primary
                  : Colors.grey.withValues(alpha: 0.2),
            ),
          ),
          child: InkWell(
            onTap: () => _focusMember(uid),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundImage:
                      photoURL != null && photoURL.isNotEmpty
                          ? NetworkImage(photoURL)
                          : null,
                      child: photoURL == null || photoURL.isEmpty
                          ? const Icon(Icons.person)
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            isDriver ? 'Driver' : 'Passenger',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDriver
                                  ? Colors.deepPurple
                                  : Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_isDriver && !isDriver && active)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Remove passenger',
                        onPressed: () => _removeMember(uid, name),
                        icon: const Icon(
                          Icons.person_remove_alt_1,
                          size: 19,
                          color: Colors.red,
                        ),
                      ),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    Icon(
                      isLive ? Icons.circle : Icons.circle_outlined,
                      size: 10,
                      color: isLive ? Colors.green : Colors.grey,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isLive ? 'Live location' : 'Offline',
                      style: const TextStyle(fontSize: 11),
                    ),
                    const Spacer(),
                    if (isMe)
                      const Text(
                        'You',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    else
                      const Icon(Icons.my_location, size: 15),
                  ],
                ),
                if (username.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '@$username',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.grey,
                      ),
                    ),
                  ),
              ],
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
      height: 65,
      child: Column(
        children: [
          Icon(icon, color: color, size: 32),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 5,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(5),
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
    final data = _data;

    if (data == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ride')),
        body: Center(
          child: Text(_notice ?? 'Loading ride...'),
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

    final markers = <Marker>[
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
        title: Text(data['title']?.toString() ?? 'Ride'),
        actions: [
          if (active && _isDriver)
            IconButton(
              tooltip: 'Invite passengers',
              onPressed: _invite,
              icon: const Icon(Icons.share),
            ),

          if (active && _isDriver)
            TextButton(
              onPressed: _endingRide ? null : _endRide,
              child: _endingRide
                  ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
                  : const Text('End Ride'),
            ),

          if (active && !_isDriver)
            TextButton(
              onPressed: _leavingRide ? null : _leaveRide,
              child: _leavingRide
                  ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
                  : const Text(
                'Leave',
                style: TextStyle(color: Colors.red),
              ),
            ),
        ],
      ),

      body: Column(
        children: [
          if (!active)
            const MaterialBanner(
              content: Text('This ride has ended.'),
              leading: Icon(Icons.info_outline),
              actions: [SizedBox.shrink()],
            ),

          if (_notice != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Text(_notice!),
            ),

          // MAP
          Expanded(
            flex: 3,
            child: FlutterMap(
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
                      ),
                    ],
                  ),

                MarkerLayer(markers: markers),

                const SimpleAttributionWidget(
                  source: Text('OpenStreetMap contributors'),
                ),
              ],
            ),
          ),

          // MEMBER MANAGER
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            color: Theme.of(context).colorScheme.surfaceContainerLow,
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
                        color: Theme.of(context)
                            .colorScheme.primaryContainer,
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
                      IconButton(
                        tooltip: 'Invite members',
                        onPressed: _invite,
                        icon: const Icon(Icons.person_add_alt_1),
                      ),
                  ],
                ),

                const SizedBox(height: 8),

                SizedBox(
                  height: 105,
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

          const Divider(height: 1),

          // CHAT HEADER
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            child: Row(
              children: [
                const Icon(Icons.chat_outlined),
                const SizedBox(width: 8),
                const Text(
                  'Ride Chat',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Text(
                  _isDriver ? 'Driver' : 'Passenger',
                  style: const TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),

          // CHAT MESSAGES
          Expanded(
            flex: 2,
            child: StreamBuilder<
                QuerySnapshot<Map<String, dynamic>>>(
              stream: _ride
                  .collection('messages')
                  .orderBy('sentAt', descending: true)
                  .limit(100)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Unable to load chat.'),
                  );
                }

                if (snapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final messages = snapshot.data?.docs ?? [];

                if (messages.isEmpty) {
                  return const Center(
                    child: Text('No messages yet. Say hello!'),
                  );
                }

                return ListView.builder(
                  reverse: true,
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index].data();

                    final isMe =
                        message['senderId'] == _user.uid;

                    return ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 16,
                        child: Icon(
                          isMe
                              ? Icons.person
                              : Icons.person_outline,
                          size: 18,
                        ),
                      ),
                      title: Text(
                        message['text']?.toString() ?? '',
                      ),
                      subtitle: Text(
                        isMe
                            ? 'You'
                            : message['name']?.toString() ?? 'Member',
                      ),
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
                padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        textCapitalization:
                        TextCapitalization.sentences,
                        onSubmitted: (_) => _sendMessage(),
                        decoration: const InputDecoration(
                          hintText: 'Write a message...',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      onPressed: _sending ? null : _sendMessage,
                      icon: _sending
                          ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                          : const Icon(Icons.send),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
