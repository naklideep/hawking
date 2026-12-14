
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';

class CreateRideScreen extends StatefulWidget {
  const CreateRideScreen({super.key});

  @override
  State<CreateRideScreen> createState() => _CreateRideScreenState();
}

class _CreateRideScreenState extends State<CreateRideScreen> {
  final TextEditingController _titleController =
  TextEditingController();

  final RideService _rideService = RideService();

  LatLng? _start;
  LatLng? _end;

  bool _saving = false;

  static const LatLng _defaultCenter =
  LatLng(21.1702, 72.8311);

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _onMapTap(
      TapPosition tapPosition,
      LatLng point,
      ) {
    if (_saving) return;

    setState(() {
      if (_start == null || _end != null) {
        _start = point;
        _end = null;
      } else {
        _end = point;
      }
    });
  }

  Future<void> _createRide() async {
    if (_start == null || _end == null) {
      _showMessage(
        'Please select pickup and destination.',
      );
      return;
    }

    final authProvider = context.read<AuthProvider>();
    final user = authProvider.userModel;

    if (user == null) {
      _showMessage(
        'Please log in before creating a ride.',
      );
      return;
    }

    setState(() => _saving = true);

    try {
      // Save ride immediately.
      // OSRM calculation happens in the background
      // inside RideService.
      final rideId = await _rideService.createRide(
        user.uid,
        _titleController.text.trim().isEmpty
            ? 'My ride'
            : _titleController.text.trim(),
        _start!,
        _end!,
      );

      if (!mounted) return;

      // Open the ride screen as soon as Firestore
      // confirms that the ride has been saved.
      context.pushReplacement('/ride/$rideId');
    } catch (e) {
      if (!mounted) return;

      _showMessage(
        e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  Marker _buildMarker(
      LatLng point,
      Color color,
      String label,
      ) {
    return Marker(
      point: point,
      width: 90,
      height: 65,
      child: Column(
        children: [
          Icon(
            Icons.location_pin,
            color: color,
            size: 38,
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _coordinateText(LatLng? point) {
    if (point == null) return 'Not selected';

    return '${point.latitude.toStringAsFixed(5)}, '
        '${point.longitude.toStringAsFixed(5)}';
  }

  @override
  Widget build(BuildContext context) {
    final instruction = _start == null
        ? 'Tap the map to select your pickup location'
        : _end == null
        ? 'Now tap the map to select your destination'
        : 'Locations selected! You can create your ride.';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Create a Ride'),
      ),
      body: Column(
        children: [
          // RIDE TITLE
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _titleController,
              textCapitalization:
              TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Ride name',
                hintText: 'Example: Surat to Bardoli',
                prefixIcon: Icon(
                  Icons.drive_file_rename_outline,
                ),
                border: OutlineInputBorder(),
              ),
            ),
          ),

          // PICKUP AND DESTINATION
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
            ),
            child: Column(
              children: [
                _locationRow(
                  icon: Icons.trip_origin,
                  color: Colors.green,
                  title: 'Pickup',
                  value: _coordinateText(_start),
                ),
                const SizedBox(height: 10),
                _locationRow(
                  icon: Icons.location_on,
                  color: Colors.red,
                  title: 'Destination',
                  value: _coordinateText(_end),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // MAP INSTRUCTION
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(
              horizontal: 16,
            ),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context)
                  .colorScheme
                  .secondaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              instruction,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),

          const SizedBox(height: 12),

          // MAP
          Expanded(
            child: FlutterMap(
              options: MapOptions(
                initialCenter: _defaultCenter,
                initialZoom: 12,
                onTap: _onMapTap,
              ),
              children: [
                TileLayer(
                  urlTemplate:
                  'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName:
                  'com.pubsub.pubsub_chat',
                ),

                MarkerLayer(
                  markers: [
                    if (_start != null)
                      _buildMarker(
                        _start!,
                        Colors.green,
                        'PICKUP',
                      ),

                    if (_end != null)
                      _buildMarker(
                        _end!,
                        Colors.red,
                        'DESTINATION',
                      ),
                  ],
                ),

                const SimpleAttributionWidget(
                  source: Text(
                    'OpenStreetMap contributors',
                  ),
                ),
              ],
            ),
          ),

          // BOTTOM ACTIONS
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (_start != null || _end != null)
                    TextButton.icon(
                      onPressed: _saving
                          ? null
                          : () {
                        setState(() {
                          _start = null;
                          _end = null;
                        });
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reset locations'),
                    ),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed:
                      _end == null || _saving
                          ? null
                          : _createRide,
                      icon: _saving
                          ? const SizedBox(
                        height: 18,
                        width: 18,
                        child:
                        CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                          : const Icon(Icons.add_road),
                      label: Text(
                        _saving
                            ? 'Creating ride...'
                            : 'Create Ride',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _locationRow({
    required IconData icon,
    required Color color,
    required String title,
    required String value,
  }) {
    return Row(
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment:
            CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.grey,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
