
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

  bool get _isDriver => _data?['driverId'] == _user.uid;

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

        setState(() {
          _data = newData;
          _notice = null;
        });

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

  void _watchOtherLocations() {
    _locationSub?.cancel();

    final locations = _ride.collection('locations');

    if (_isDriver) {
      // Driver can see all passenger locations.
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
        onError: (error) => _show('Location error: $error'),
      );
    } else {
      // Passenger can see the driver's location.
      final driverId = _data!['driverId'] as String;

      _locationSub = locations.doc(driverId).snapshots().listen(
            (snapshot) {
          if (!mounted) return;

          setState(() {
            _others = {
              if (snapshot.exists) driverId: snapshot.data()!,
            };
          });
        },
        onError: (error) => _show('Location error: $error'),
      );
    }
  }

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

      if (!mounted || _data?['active'] != true) return;

      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).listen(
            (position) async {
          if (!mounted || _data?['active'] != true) return;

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

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();

    if (text.isEmpty || _sending) return;

    if (_data?['active'] != true) {
      _show('This ride has ended.');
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

  @override
  void dispose() {
    _rideSub?.cancel();
    _gpsSub?.cancel();
    _locationSub?.cancel();
    _messageController.dispose();

    super.dispose();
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
            entry.key == data['driverId']
                ? Icons.directions_car
                : Icons.person_pin_circle,
            Colors.deepOrange,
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

          Expanded(
            flex: 3,
            child: FlutterMap(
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

          const Divider(height: 1),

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
                          isMe ? Icons.person : Icons.person_outline,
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

          if (active)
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
