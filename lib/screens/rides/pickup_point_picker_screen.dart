
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class PickupPointPickerScreen extends StatefulWidget {
  final LatLng? initialPoint;

  const PickupPointPickerScreen({
    super.key,
    this.initialPoint,
  });

  @override
  State<PickupPointPickerScreen> createState() =>
      _PickupPointPickerScreenState();
}

class _PickupPointPickerScreenState
    extends State<PickupPointPickerScreen> {
  LatLng? _selectedPoint;
  bool _loadingLocation = false;

  static const LatLng _defaultLocation =
  LatLng(21.1702, 72.8311);

  @override
  void initState() {
    super.initState();
    _selectedPoint = widget.initialPoint;
    if (_selectedPoint == null) {
      _getCurrentLocation();
    }
  }

  Future<void> _getCurrentLocation() async {
    if (_loadingLocation) return;

    setState(() => _loadingLocation = true);

    try {
      final enabled =
      await Geolocator.isLocationServiceEnabled();

      if (!enabled) {
        throw Exception('Please enable device location.');
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission is required.');
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      if (!mounted) return;

      setState(() {
        _selectedPoint = LatLng(
          position.latitude,
          position.longitude,
        );
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loadingLocation = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final center = _selectedPoint ?? _defaultLocation;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose Pickup Point'),
      ),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: center,
              initialZoom: 16,
              onTap: (tapPosition, point) {
                setState(() => _selectedPoint = point);
              },
            ),
            children: [
              TileLayer(
                urlTemplate:
                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.pubsub.pubsub_chat',
              ),
              if (_selectedPoint != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _selectedPoint!,
                      width: 60,
                      height: 60,
                      child: const Icon(
                        Icons.location_on,
                        color: Colors.red,
                        size: 48,
                      ),
                    ),
                  ],
                ),
              const SimpleAttributionWidget(
                source: Text('OpenStreetMap contributors'),
              ),
            ],
          ),

          Positioned(
            top: 16,
            left: 16,
            right: 16,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Tap anywhere on the map to place your pickup marker.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
          ),

          Positioned(
            right: 16,
            bottom: 100,
            child: FloatingActionButton(
              heroTag: 'pickup_current_location',
              onPressed:
              _loadingLocation ? null : _getCurrentLocation,
              child: _loadingLocation
                  ? const CircularProgressIndicator()
                  : const Icon(Icons.my_location),
            ),
          ),

          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: FilledButton.icon(
              onPressed: _selectedPoint == null
                  ? null
                  : () => Navigator.pop(
                context,
                _selectedPoint,
              ),
              icon: const Icon(Icons.check),
              label: const Text('Confirm Pickup Point'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.all(16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
