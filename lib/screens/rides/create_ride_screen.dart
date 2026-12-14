
import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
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
  final RideService _rideService = RideService();
  final MapController _mapController = MapController();

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _pickupController = TextEditingController();
  final TextEditingController _destinationController =
  TextEditingController();

  static const LatLng _defaultCenter = LatLng(21.1702, 72.8311);

  LatLng? _start;
  LatLng? _end;

  List<LatLng> _routePoints = [];

  bool _saving = false;
  bool _gettingLocation = false;
  bool _searching = false;

  String? _searchingField;
  String? _searchError;

  Timer? _routeDebounce;
  String _coordinateText(LatLng? point) {
    if (point == null) return 'Not selected';

    return '${point.latitude.toStringAsFixed(5)}, '
        '${point.longitude.toStringAsFixed(5)}';
  }
  @override
  void dispose() {
    _routeDebounce?.cancel();
    _titleController.dispose();
    _pickupController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  // --------------------------------------------------
  // MAP SELECTION
  // --------------------------------------------------

  void _onMapTap(TapPosition tapPosition, LatLng point) {
    if (_saving) return;

    setState(() {
      if (_start == null || _end != null) {
        _start = point;
        _end = null;
        _pickupController.text = _coordinateText(point);
        _destinationController.clear();
        _routePoints.clear();
      } else {
        _end = point;
        _destinationController.text = _coordinateText(point);
      }
    });

    _updateRoutePreview();
  }

  void _clearLocation(bool isPickup) {
    setState(() {
      if (isPickup) {
        _start = null;
        _pickupController.clear();
      } else {
        _end = null;
        _destinationController.clear();
      }

      _routePoints.clear();
    });
  }

  // --------------------------------------------------
  // PLACE SEARCH - OPENSTREETMAP NOMINATIM
  // --------------------------------------------------

  Future<void> _searchPlace(String query, bool isPickup) async {
    if (query.trim().length < 3) {
      _showMessage('Enter at least 3 characters to search.');
      return;
    }

    setState(() {
      _searching = true;
      _searchingField = isPickup ? 'pickup' : 'destination';
      _searchError = null;
    });

    try {
      final uri = Uri.https(
        'nominatim.openstreetmap.org',
        '/search',
        {
          'q': query.trim(),
          'format': 'jsonv2',
          'limit': '6',
          'addressdetails': '1',
        },
      );

      final response = await http.get(
        uri,
        headers: {
          'User-Agent': 'PubSubChat/1.0 (ride location search)',
        },
      );

      if (response.statusCode != 200) {
        throw Exception('Location search failed. Try again.');
      }

      final List<dynamic> results = jsonDecode(response.body);

      if (!mounted) return;

      if (results.isEmpty) {
        setState(() {
          _searchError = 'No places found. Try another search.';
        });
        return;
      }

      await _showSearchResults(results, isPickup);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _searchError = 'Could not search locations. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _searching = false;
          _searchingField = null;
        });
      }
    }
  }

  Future<void> _showSearchResults(
      List<dynamic> results,
      bool isPickup,
      ) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.65,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFFF8F9FF),
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(28),
            ),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD6DAE6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
                  child: Row(
                    children: [
                      Icon(
                        isPickup
                            ? Icons.trip_origin_rounded
                            : Icons.location_on_rounded,
                        color: isPickup
                            ? const Color(0xFF22A477)
                            : const Color(0xFFE45C67),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Select ${isPickup ? 'pickup' : 'destination'}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF26334D),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(16),
                    itemCount: results.length,
                    separatorBuilder: (_, __) =>
                    const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = results[index];
                      final name = item['display_name']?.toString() ??
                          'Unknown location';

                      final point = LatLng(
                        double.parse(item['lat'].toString()),
                        double.parse(item['lon'].toString()),
                      );

                      return Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          leading: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEAF0FF),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: const Icon(
                              Icons.place_outlined,
                              color: Color(0xFF5577D9),
                            ),
                          ),
                          title: Text(
                            name,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            _selectPlace(point, name, isPickup);
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _selectPlace(
      LatLng point,
      String name,
      bool isPickup,
      ) {
    setState(() {
      if (isPickup) {
        _start = point;
        _pickupController.text = name;
      } else {
        _end = point;
        _destinationController.text = name;
      }
    });

    _moveToSelection(point);
    _updateRoutePreview();
  }

  // --------------------------------------------------
  // CURRENT LOCATION
  // --------------------------------------------------

  Future<void> _useCurrentLocation() async {
    if (_gettingLocation || _saving) return;

    setState(() => _gettingLocation = true);

    try {
      final serviceEnabled =
      await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        throw Exception('Please enable location services.');
      }

      LocationPermission permission =
      await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission is required.');
      }

      final position = await Geolocator.getCurrentPosition();

      if (!mounted) return;

      final point = LatLng(
        position.latitude,
        position.longitude,
      );

      setState(() {
        _start = point;
        _pickupController.text = 'Current location';
      });

      _moveToSelection(point);
      _updateRoutePreview();
    } catch (e) {
      if (mounted) {
        _showMessage(
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _gettingLocation = false);
      }
    }
  }

  void _moveToSelection(LatLng point) {
    _mapController.move(point, 14);
  }

  // --------------------------------------------------
  // OSRM ROUTE PREVIEW
  // --------------------------------------------------

  void _updateRoutePreview() {
    _routeDebounce?.cancel();

    if (_start == null || _end == null) {
      setState(() => _routePoints = []);
      return;
    }

    _routeDebounce = Timer(
      const Duration(milliseconds: 350),
      _loadRoutePreview,
    );
  }

  Future<void> _loadRoutePreview() async {
    final start = _start;
    final end = _end;

    if (start == null || end == null) return;

    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
            '${start.longitude},${start.latitude};'
            '${end.longitude},${end.latitude}'
            '?overview=full&geometries=geojson',
      );

      final response = await http.get(uri);

      if (response.statusCode != 200) return;

      final data = jsonDecode(response.body);
      final routes = data['routes'] as List<dynamic>;

      if (routes.isEmpty) return;

      final coordinates =
      routes.first['geometry']['coordinates'] as List<dynamic>;

      final points = coordinates.map((coordinate) {
        return LatLng(
          (coordinate[1] as num).toDouble(),
          (coordinate[0] as num).toDouble(),
        );
      }).toList();

      if (!mounted || _start != start || _end != end) return;

      setState(() => _routePoints = points);

      if (points.isNotEmpty) {
        final bounds = LatLngBounds.fromPoints(points);

        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.fromLTRB(45, 170, 45, 300),
          ),
        );
      }
    } catch (e) {
      debugPrint('Route preview error: $e');
    }
  }

  // --------------------------------------------------
  // CREATE RIDE - EXISTING RIDESERVICE FLOW
  // --------------------------------------------------

  Future<void> _createRide() async {
    if (_start == null || _end == null) {
      _showMessage('Please select pickup and destination.');
      return;
    }

    if (_start == _end) {
      _showMessage('Pickup and destination cannot be the same.');
      return;
    }

    final user = context.read<AuthProvider>().userModel;

    if (user == null) {
      _showMessage('Please log in before creating a ride.');
      return;
    }

    setState(() => _saving = true);

    try {
      final rideId = await _rideService.createRide(
        user.uid,
        _titleController.text.trim().isEmpty
            ? 'My ride'
            : _titleController.text.trim(),
        _start!,
        _end!,
      );

      if (!mounted) return;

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
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF26334D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // MAP MARKERS
  // --------------------------------------------------

  Marker _buildMarker(
      LatLng point,
      Color color,
      String label,
      ) {
    return Marker(
      point: point,
      width: 100,
      height: 78,
      alignment: Alignment.topCenter,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 9,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(9),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Icon(
            Icons.location_on_rounded,
            color: color,
            size: 34,
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // GLASS UI COMPONENTS
  // --------------------------------------------------

  Widget _glassPanel({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(16),
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.95),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF425A91)
                    .withValues(alpha: 0.10),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _locationField({
    required bool isPickup,
  }) {
    final controller =
    isPickup ? _pickupController : _destinationController;

    final selected = isPickup ? _start != null : _end != null;

    final color = isPickup
        ? const Color(0xFF22A477)
        : const Color(0xFFE45C67);

    final isLoading = _searching &&
        _searchingField == (isPickup ? 'pickup' : 'destination');

    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            isPickup
                ? Icons.trip_origin_rounded
                : Icons.location_on_rounded,
            color: color,
            size: 20,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: TextField(
            controller: controller,
            enabled: !_saving,
            textInputAction: TextInputAction.search,
            onSubmitted: (value) => _searchPlace(value, isPickup),
            style: const TextStyle(
              color: Color(0xFF26334D),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: isPickup
                  ? 'Search pickup location'
                  : 'Search destination',
              hintStyle: const TextStyle(
                color: Color(0xFF9AA4B8),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              border: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
        if (isLoading)
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else if (selected)
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _saving
                ? null
                : () => _clearLocation(isPickup),
            icon: const Icon(
              Icons.close_rounded,
              color: Color(0xFF8993A7),
              size: 19,
            ),
          )
        else
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _saving
                ? null
                : () => _searchPlace(controller.text, isPickup),
            icon: const Icon(
              Icons.search_rounded,
              color: Color(0xFF5577D9),
              size: 21,
            ),
          ),
      ],
    );
  }

  Widget _locationPanel() {
    return _glassPanel(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Your route',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF26334D),
                  ),
                ),
              ),
              if (_start != null && _end != null)
                const Text(
                  'READY',
                  style: TextStyle(
                    color: Color(0xFF22A477),
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 15),
          _locationField(isPickup: true),
          Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Row(
              children: [
                Container(
                  width: 1.5,
                  height: 17,
                  color: const Color(0xFFD9DEEA),
                ),
              ],
            ),
          ),
          _locationField(isPickup: false),
          const SizedBox(height: 12),
          const Divider(height: 1, color: Color(0xFFE9ECF3)),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.edit_road_rounded,
                color: Color(0xFF7188C8),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _start == null
                      ? 'Choose your pickup point'
                      : _end == null
                      ? 'Now choose your destination'
                      : _routePoints.isNotEmpty
                      ? 'Route preview ready'
                      : 'Locations selected',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF7E8AA3),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: _saving
                    ? null
                    : () {
                  setState(() {
                    _start = null;
                    _end = null;
                    _routePoints.clear();
                    _pickupController.clear();
                    _destinationController.clear();
                  });
                },
                child: const Text(
                  'Reset',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _titleController,
            enabled: !_saving,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Ride name (e.g. Surat to Bardoli)',
              prefixIcon: const Icon(
                Icons.drive_file_rename_outline_rounded,
                size: 20,
              ),
              filled: true,
              fillColor: const Color(0xFFF1F4FA),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
            ),
          ),
          const SizedBox(height: 13),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: _start == null || _end == null || _saving
                  ? null
                  : _createRide,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF526FD1),
                disabledBackgroundColor: const Color(0xFFD5DCEC),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
              icon: _saving
                  ? const SizedBox(
                width: 19,
                height: 19,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
                  : const Icon(Icons.add_road_rounded),
              label: Text(
                _saving ? 'Creating ride...' : 'Create Ride',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapControl({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(15),
      elevation: 3,
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: SizedBox(
          width: 45,
          height: 45,
          child: Icon(
            icon,
            color: const Color(0xFF526FD1),
            size: 21,
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // MAIN SCREEN
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF7F8FC),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: _saving ? null : () => context.pop(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text(
          'Create a ride',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: Color(0xFF26334D),
          ),
        ),
        centerTitle: false,
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _defaultCenter,
                initialZoom: 12,
                onTap: _onMapTap,
              ),
              children: [
                TileLayer(
                  urlTemplate:
                  'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.pubsub.pubsub_chat',
                ),
                if (_routePoints.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _routePoints,
                        strokeWidth: 5,
                        color: const Color(0xFF526FD1),
                        borderStrokeWidth: 2,
                        borderColor: Colors.white,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (_start != null)
                      _buildMarker(
                        _start!,
                        const Color(0xFF22A477),
                        'PICKUP',
                      ),
                    if (_end != null)
                      _buildMarker(
                        _end!,
                        const Color(0xFFE45C67),
                        'DESTINATION',
                      ),
                  ],
                ),
                const SimpleAttributionWidget(
                  source: Text('OpenStreetMap contributors'),
                ),
              ],
            ),
          ),

          // Map controls
          Positioned(
            top: 16,
            right: 16,
            child: Column(
              children: [
                _mapControl(
                  icon: Icons.my_location_rounded,
                  onTap: _useCurrentLocation,
                ),
                const SizedBox(height: 9),
                _mapControl(
                  icon: Icons.add_rounded,
                  onTap: () {
                    final zoom = _mapController.camera.zoom;
                    _mapController.move(
                      _mapController.camera.center,
                      zoom + 1,
                    );
                  },
                ),
                const SizedBox(height: 9),
                _mapControl(
                  icon: Icons.remove_rounded,
                  onTap: () {
                    final zoom = _mapController.camera.zoom;
                    _mapController.move(
                      _mapController.camera.center,
                      zoom - 1,
                    );
                  },
                ),
              ],
            ),
          ),

          // Map selection hint
          if (_start == null || _end == null)
            Positioned(
              top: 16,
              left: 16,
              right: 75,
              child: _glassPanel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.touch_app_rounded,
                      color: Color(0xFF526FD1),
                      size: 20,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        _start == null
                            ? 'Search or tap the map to select pickup'
                            : 'Search or tap the map to select destination',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF52607A),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Bottom glass panel
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: _locationPanel(),
          ),

          if (_gettingLocation)
            Positioned(
              top: 75,
              left: 0,
              right: 0,
              child: Center(
                child: _glassPanel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Finding your location...',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
