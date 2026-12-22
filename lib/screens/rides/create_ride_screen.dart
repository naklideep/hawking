
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';
import 'ride_details_sheet.dart';

// ---------------------------------------------------------------------------
// SAVE ROUTE DIALOG
// ---------------------------------------------------------------------------

class SaveRouteDialog extends StatefulWidget {
  const SaveRouteDialog({
    super.key,
    required this.initialName,
    required this.isEditing,
  });

  final String initialName;
  final bool isEditing;

  @override
  State<SaveRouteDialog> createState() => _SaveRouteDialogState();
}

class _SaveRouteDialogState extends State<SaveRouteDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.isEditing ? 'Update saved route' : 'Save route',
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Route name',
          hintText: 'e.g. Surat to Bardoli',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(context, _controller.text.trim());
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// ENUM
// ---------------------------------------------------------------------------

enum _RideField { start, destination, pickup }

// Breakpoint where the panel and the map sit side by side.
const double _wideBreakpoint = 720;

// Minimum height for the side-by-side layout. A phone in landscape is wide
// but short, so it falls back to the stacked layout instead.
const double _wideMinHeight = 400;

// ---------------------------------------------------------------------------
// CREATE RIDE SCREEN
// ---------------------------------------------------------------------------

class CreateRideScreen extends StatefulWidget {
  const CreateRideScreen({
    super.key,
    this.initialData,
  });

  final Map<String, dynamic>? initialData;

  @override
  State<CreateRideScreen> createState() => _CreateRideScreenState();
}

class _CreateRideScreenState extends State<CreateRideScreen> {
  final RideService _rideService = RideService();
  final MapController _mapController = MapController();

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _startController = TextEditingController();
  final TextEditingController _destinationController =
  TextEditingController();
  final TextEditingController _pickupController = TextEditingController();

  static const LatLng _defaultCenter = LatLng(21.1702, 72.8311);

  LatLng? _start;
  LatLng? _end;
  LatLng? _pickup;

  _RideField? _target;

  List<LatLng> _routePoints = [];

  // True while ANY save is running (route save or ride creation).
  bool _saving = false;

  // True only while the ride itself is being created. Drives the Create Ride
  // button spinner so Save Route does not make it look like a ride is created.
  bool _creating = false;

  // Guards against a double tap opening two detail sheets.
  bool _detailsOpen = false;

  bool _gettingLocation = false;
  bool _searching = false;

  _RideField? _searchingField;

  Timer? _routeDebounce;

  String? _savedRouteId;
  bool _editingSavedRoute = false;
  // Return ride support
  String? _previousRideId;
  bool _isReturnRide = false;
  int _carryOverCount = 0;


  // Keeps the map (zoom, position) alive when the layout switches between
  // narrow and wide (rotation, window resize).
  final GlobalKey _mapKey = GlobalKey();

  // Set during build; used by fitCamera so routes land above the panel.
  EdgeInsets _mapPadding = const EdgeInsets.all(70);

  // -------------------------------------------------------------------------
  // INITIAL DATA
  // -------------------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  LatLng? _parseLocation(dynamic value) {
    if (value is GeoPoint) {
      return LatLng(value.latitude, value.longitude);
    }

    if (value is LatLng) {
      return value;
    }

    if (value is Map) {
      final lat = value['latitude'] ?? value['lat'];
      final lng = value['longitude'] ?? value['lng'];

      if (lat is num && lng is num) {
        return LatLng(lat.toDouble(), lng.toDouble());
      }
    }

    return null;
  }

  void _loadInitialData() {
    final data = widget.initialData;
    if (data == null) return;

    _savedRouteId = data['savedRouteId']?.toString();
    _editingSavedRoute = data['mode'] == 'edit';

// Return ride support
    _previousRideId = data['previousRideId']?.toString();
    _isReturnRide =
        data['mode'] == 'reuse' && _previousRideId != null;

    _start = _parseLocation(data['start']);
    _end = _parseLocation(data['end']);
    _pickup = _parseLocation(data['pickup']);

    _startController.text =
        data['startName']?.toString() ?? _coordinateText(_start);

    _destinationController.text =
        data['endName']?.toString() ?? _coordinateText(_end);

    _pickupController.text =
        data['pickupName']?.toString() ?? _coordinateText(_pickup);

    _titleController.text =
        data['name']?.toString() ??
            data['title']?.toString() ??
            '';

    _previousRideId = data['previousRideId']?.toString();
    _carryOverCount = (data['carryOverCount'] as num?)?.toInt() ?? 0;

    if (_start != null && _end != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        _updateRoutePreview();

        final points = <LatLng>[_start!, _end!];

        if (_pickup != null) {
          points.add(_pickup!);
        }

        _fitMapToPoints(points);
      });
    }
  }

  void _fitMapToPoints(List<LatLng> points) {
    if (points.isEmpty || !mounted) return;

    try {
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: _mapPadding,
        ),
      );
    } catch (e) {
      debugPrint('Map camera error: $e');
    }
  }

  // -------------------------------------------------------------------------
  // FIELD HELPERS
  // -------------------------------------------------------------------------

  LatLng? _pointOf(_RideField field) {
    switch (field) {
      case _RideField.start:
        return _start;
      case _RideField.destination:
        return _end;
      case _RideField.pickup:
        return _pickup;
    }
  }

  TextEditingController _controllerOf(_RideField field) {
    switch (field) {
      case _RideField.start:
        return _startController;
      case _RideField.destination:
        return _destinationController;
      case _RideField.pickup:
        return _pickupController;
    }
  }

  String _nameOf(_RideField field) {
    switch (field) {
      case _RideField.start:
        return 'start point';
      case _RideField.destination:
        return 'destination';
      case _RideField.pickup:
        return 'pickup point';
    }
  }

  String _markerLabelOf(_RideField field) {
    switch (field) {
      case _RideField.start:
        return 'START';
      case _RideField.destination:
        return 'DESTINATION';
      case _RideField.pickup:
        return 'PICKUP';
    }
  }

  Color _colorOf(_RideField field) {
    switch (field) {
      case _RideField.start:
        return const Color(0xFF22A477);
      case _RideField.destination:
        return const Color(0xFFE45C67);
      case _RideField.pickup:
        return const Color(0xFFF29D38);
    }
  }

  IconData _iconOf(_RideField field) {
    switch (field) {
      case _RideField.start:
        return Icons.trip_origin_rounded;
      case _RideField.destination:
        return Icons.location_on_rounded;
      case _RideField.pickup:
        return Icons.hail_rounded;
    }
  }

  void _setPoint(_RideField field, LatLng point, String text) {
    switch (field) {
      case _RideField.start:
        _start = point;
        break;
      case _RideField.destination:
        _end = point;
        break;
      case _RideField.pickup:
        _pickup = point;
        break;
    }

    _controllerOf(field).text = text;
  }

  _RideField? _tapTarget() {
    if (_target != null) return _target;
    if (_start == null) return _RideField.start;
    if (_end == null) return _RideField.destination;
    if (_pickup == null) return _RideField.pickup;
    return null;
  }

  bool get _allSelected =>
      _start != null && _end != null && _pickup != null;

  String _coordinateText(LatLng? point) {
    if (point == null) return 'Not selected';

    return '${point.latitude.toStringAsFixed(5)}, '
        '${point.longitude.toStringAsFixed(5)}';
  }

  @override
  void dispose() {
    _routeDebounce?.cancel();
    _titleController.dispose();
    _startController.dispose();
    _destinationController.dispose();
    _pickupController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // MAP SELECTION
  // -------------------------------------------------------------------------

  void _onMapTap(TapPosition tapPosition, LatLng point) {
    if (_saving) return;

    final field = _tapTarget();

    if (field == null) {
      _showMessage('Tap a field in the panel to change that location.');
      return;
    }

    setState(() {
      _setPoint(field, point, _coordinateText(point));
      _target = null;
    });

    if (field != _RideField.pickup) {
      _updateRoutePreview();
    }
  }

  void _clearLocation(_RideField field) {
    setState(() {
      switch (field) {
        case _RideField.start:
          _start = null;
          break;
        case _RideField.destination:
          _end = null;
          break;
        case _RideField.pickup:
          _pickup = null;
          break;
      }

      _controllerOf(field).clear();
      _target = field;

      if (field != _RideField.pickup) {
        _routePoints = [];
        _routeDebounce?.cancel();
      }
    });
  }

  // -------------------------------------------------------------------------
  // PLACE SEARCH - NOMINATIM
  // -------------------------------------------------------------------------

  Future<void> _searchPlace(String query, _RideField field) async {
    if (query.trim().length < 3) {
      _showMessage('Enter at least 3 characters to search.');
      return;
    }

    setState(() {
      _searching = true;
      _searchingField = field;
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
        _showMessage('No places found. Try another search.');
        return;
      }

      await _showSearchResults(results, field);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not search locations. Please try again.');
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
      _RideField field,
      ) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      // Keeps the sheet a sensible width on tablets and web.
      constraints: const BoxConstraints(maxWidth: 560),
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
                      Icon(_iconOf(field), color: _colorOf(field)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Select ${_nameOf(field)}',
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
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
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
                            _selectPlace(point, name, field);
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
      _RideField field,
      ) {
    setState(() {
      _setPoint(field, point, name);
      _target = null;
    });

    _moveToSelection(point);

    if (field != _RideField.pickup) {
      _updateRoutePreview();
    }
  }

  // -------------------------------------------------------------------------
  // CURRENT LOCATION
  // -------------------------------------------------------------------------

  Future<void> _useCurrentLocation() async {
    if (_gettingLocation || _saving) return;

    setState(() => _gettingLocation = true);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        throw Exception('Please enable location services.');
      }

      LocationPermission permission = await Geolocator.checkPermission();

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

      final field = _tapTarget() ?? _RideField.start;

      setState(() {
        _setPoint(field, point, 'Current location');
        _target = null;
      });

      _moveToSelection(point);

      if (field != _RideField.pickup) {
        _updateRoutePreview();
      }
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
    try {
      _mapController.move(point, 14);
    } catch (e) {
      debugPrint('Map movement error: $e');
    }
  }

  // -------------------------------------------------------------------------
  // OSRM ROUTE PREVIEW
  // -------------------------------------------------------------------------

  void _updateRoutePreview() {
    _routeDebounce?.cancel();

    if (_start == null || _end == null) {
      if (_routePoints.isNotEmpty) {
        setState(() => _routePoints = []);
      }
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
      // fetchRoute returns null when the route could not be calculated.
      final points = await _rideService.fetchRoute(start, end);

      if (!mounted || _start != start || _end != end) return;

      if (points == null || points.isEmpty) {
        setState(() => _routePoints = []);
        return;
      }

      setState(() => _routePoints = points);

      _fitMapToPoints(points);
    } catch (e) {
      debugPrint('Route preview error: $e');
    }
  }

  // -------------------------------------------------------------------------
  // SAVE / UPDATE SAVED ROUTE
  // -------------------------------------------------------------------------

  Future<void> _saveCurrentRoute() async {
    if (_saving) return;

    if (!_allSelected) {
      _showMessage('Please select all three locations first.');
      return;
    }

    if (_start == _end) {
      _showMessage('Start and destination cannot be the same.');
      return;
    }

    final user = context.read<AuthProvider>().userModel;

    if (user == null) {
      _showMessage('Please log in first.');
      return;
    }

    if (_editingSavedRoute && _savedRouteId == null) {
      _showMessage('Saved route ID is missing. Reopen the route.');
      return;
    }

    // Dialog owns its controller and disposes it with its own State.
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SaveRouteDialog(
          initialName: _titleController.text.trim().isEmpty
              ? 'My saved route'
              : _titleController.text.trim(),
          isEditing: _editingSavedRoute,
        );
      },
    );

    if (!mounted || name == null) return;

    if (name.trim().isEmpty) {
      _showMessage('Please enter a route name.');
      return;
    }

    setState(() => _saving = true);

    // Remember this BEFORE saving: a first save flips _editingSavedRoute to
    // true, which would otherwise show the wrong success message.
    final wasUpdate = _editingSavedRoute;

    try {
      final start = _start!;
      final end = _end!;
      final pickup = _pickup!;

      var route = List<LatLng>.from(_routePoints);

      if (route.isEmpty) {
        route = await _rideService.fetchRoute(start, end) ?? <LatLng>[];
      }

      if (route.isEmpty) {
        route = [start, end];
      }

      if (wasUpdate) {
        await _rideService.updateSavedRoute(
          uid: user.uid,
          routeId: _savedRouteId!,
          name: name.trim(),
          start: start,
          end: end,
          pickup: pickup,
          route: route,
        );
      } else {
        final routeId = await _rideService.saveRoute(
          uid: user.uid,
          name: name.trim(),
          start: start,
          end: end,
          pickup: pickup,
          route: route,
        );

        _savedRouteId = routeId;
        _editingSavedRoute = true;
      }

      if (!mounted) return;

      setState(() {
        _titleController.text = name.trim();
        _routePoints = route;
      });

      _showMessage(
        wasUpdate
            ? 'Saved route updated successfully.'
            : 'Route saved successfully.',
      );
    } catch (e) {
      if (!mounted) return;

      _showMessage(
        'Could not save route: $e',
        long: true,
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  // -------------------------------------------------------------------------
  // CREATE RIDE
  // -------------------------------------------------------------------------

  Future<void> _createRide() async {
    // Blocks double taps and taps while a route is being saved.
    if (_saving || _detailsOpen) return;

    if (!_allSelected) {
      _showMessage(
        'Please select the start point, destination and pickup point.',
      );
      return;
    }

    if (_start == _end) {
      _showMessage('Start point and destination cannot be the same.');
      return;
    }

    final user = context.read<AuthProvider>().userModel;

    if (user == null) {
      _showMessage('Please log in before creating a ride.');
      return;
    }

    _detailsOpen = true;

    final details = await collectRideDetails(
      context,
      pickup: _pickup!,
    );

    // Return ride with passengers from the previous ride: ask once.
    // Dismissing the dialog cancels creation.
    var carryOver = false;

    if (details != null &&
        mounted &&
        _previousRideId != null &&
        _carryOverCount > 0) {
      final choice = await _askKeepPassengers(
        math.min(_carryOverCount, details.seats),
      );

      if (choice == null) {
        _detailsOpen = false;
        return;
      }

      carryOver = choice;
    }

    _detailsOpen = false;

    if (details == null || !mounted) return;

    setState(() {
      _saving = true;
      _creating = true;
    });

    try {
      final rideId = await _rideService.createRide(
        user.uid,
        _titleController.text.trim().isEmpty
            ? 'My ride'
            : _titleController.text.trim(),
        _start!,
        _end!,
        pickup: details.pickup,
        vehicleName: details.vehicleName,
        vehicleNumber: details.vehicleNumber,
        seats: details.seats,

      previousRideId: _isReturnRide ? _previousRideId : null,
carryOverMembers: _isReturnRide && carryOver,       
      );

      if (!mounted) return;

      context.pushReplacement('/ride/$rideId');
    } catch (e) {
      debugPrint('CREATE RIDE FAILED: $e');

      if (!mounted) return;

      _showMessage(
        e.toString().replaceFirst('Exception: ', ''),
        long: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _creating = false;
        });
      }
    }
  }

  // -------------------------------------------------------------------------
  // MESSAGES
  // -------------------------------------------------------------------------

  // true = keep passengers, false = start empty, null = cancelled.
  Future<bool?> _askKeepPassengers(int count) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(Icons.group_rounded),
          title: const Text('Keep your passengers?'),
          content: Text(
            count == _carryOverCount
                ? '$count passenger${count == 1 ? '' : 's'} from the '
                'previous ride can be added to this one. They will need to '
                'confirm before sharing their location.'
                : 'Your new ride has room for $count of the '
                '$_carryOverCount passengers from the previous ride. '
                'They will need to confirm before sharing their location.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Start empty'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text('Keep $count'),
            ),
          ],
        );
      },
    );
  }

  void _showMessage(String message, {bool long = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(seconds: long ? 8 : 4),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF26334D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // MAP MARKERS
  // -------------------------------------------------------------------------

  Marker _buildMarker(_RideField field) {
    final color = _colorOf(field);

    return Marker(
      point: _pointOf(field)!,
      width: 130, // wide enough for "DESTINATION" at larger text sizes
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
              _markerLabelOf(field),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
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

  // -------------------------------------------------------------------------
  // GLASS UI COMPONENTS
  // -------------------------------------------------------------------------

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
                color: const Color(0xFF425A91).withValues(alpha: 0.10),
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

  Widget _locationField(_RideField field) {
    final controller = _controllerOf(field);
    final selected = _pointOf(field) != null;
    final color = _colorOf(field);
    final isTarget = _target == field;
    final isLoading = _searching && _searchingField == field;

    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: isTarget ? 0.25 : 0.10),
            borderRadius: BorderRadius.circular(12),
            border: isTarget ? Border.all(color: color, width: 1.5) : null,
          ),
          child: Icon(_iconOf(field), color: color, size: 20),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: TextField(
            controller: controller,
            enabled: !_saving,
            textInputAction: TextInputAction.search,
            // Keeps the focused field visible inside the scroll area when the
            // keyboard is open.
            scrollPadding: const EdgeInsets.only(bottom: 40),
            onTap: () => setState(() => _target = field),
            onSubmitted: (value) => _searchPlace(value, field),
            style: const TextStyle(
              color: Color(0xFF26334D),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: 'Search ${_nameOf(field)}',
              hintStyle: const TextStyle(
                color: Color(0xFF9AA4B8),
                fontSize: 15,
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
            onPressed: _saving ? null : () => _clearLocation(field),
            icon: const Icon(
              Icons.close_rounded,
              color: Color(0xFF8993A7),
              size: 19,
            ),
          )
        else
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed:
            _saving ? null : () => _searchPlace(controller.text, field),
            icon: const Icon(
              Icons.search_rounded,
              color: Color(0xFF5577D9),
              size: 21,
            ),
          ),
      ],
    );
  }

  Widget _connector() {
    return const Padding(
      padding: EdgeInsets.only(left: 18),
      child: Row(
        children: [
          SizedBox(
            width: 1.5,
            height: 10,
          ),
        ],
      ),
    );
  }

  String _statusText() {
    final field = _tapTarget();

    if (field == null) return 'All locations selected';

    if (_target != null) {
      return 'Tap the map to set the ${_nameOf(field)}';
    }

    switch (field) {
      case _RideField.start:
        return 'Choose your start point';
      case _RideField.destination:
        return 'Now choose your destination';
      case _RideField.pickup:
        return 'Finally, choose where passengers will meet you';
    }
  }

  // Tells the user exactly why Create Ride is disabled.
  String _missingText() {
    final missing = <String>[
      if (_start == null) 'start point',
      if (_end == null) 'destination',
      if (_pickup == null) 'pickup point',
    ];

    if (missing.isEmpty) return '';
    return 'Still needed: ${missing.join(', ')}';
  }

  // Extra vertical room around each location row.
  Widget _roomy(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: child,
    );
  }

  void _resetAll() {
    setState(() {
      _start = null;
      _end = null;
      _pickup = null;
      _target = null;
      _routePoints = [];
      _routeDebounce?.cancel();
      _startController.clear();
      _destinationController.clear();
      _pickupController.clear();
      _titleController.clear();
      _savedRouteId = null;
      _editingSavedRoute = false;
    });
  }

  // Compact panel: everything visible at once, no scrolling and no
  // collapsing. Save Route and Create Ride share one row.
  // [compact] is used when space is tight (keyboard open, short screens): the
  // same widgets, just smaller gaps and buttons, so focus is never lost.
  Widget _locationPanel({required bool compact}) {
    final top = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Your ride',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF26334D),
                ),
              ),
            ),
            if (_allSelected)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Text(
                  'READY',
                  style: TextStyle(
                    color: Color(0xFF22A477),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  ),
                ),
              ),
            TextButton(
              onPressed: _saving ? null : _resetAll,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 40),
              ),
              child: const Text(
                'Reset',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _roomy(_locationField(_RideField.start)),
        _connector(),
        _roomy(_locationField(_RideField.destination)),
        _connector(),
        _roomy(_locationField(_RideField.pickup)),
        const SizedBox(height: 16),
        TextField(
          controller: _titleController,
          enabled: !_saving,
          textCapitalization: TextCapitalization.sentences,
          scrollPadding: const EdgeInsets.only(bottom: 40),
          style: const TextStyle(fontSize: 15.5),
          decoration: InputDecoration(
            hintText: 'Ride name (e.g. Surat to Bardoli)',
            prefixIcon: const Icon(
              Icons.drive_file_rename_outline_rounded,
              size: 20,
            ),
            filled: true,
            fillColor: const Color(0xFFF1F4FA),
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 17,
            ),
          ),
        ),
      ],
    );

    // Save Route + Create Ride (+ hint).
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: compact ? 8 : 18),
        Row(
          children: [
            // SAVE / UPDATE ROUTE
            Expanded(
              flex: 2,
              child: SizedBox(
                height: compact ? 48 : 56,
                child: OutlinedButton.icon(
                  onPressed:
                  !_allSelected || _saving ? null : _saveCurrentRoute,
                  icon: (_saving && !_creating)
                      ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                      : Icon(
                    _editingSavedRoute
                        ? Icons.bookmark_added_rounded
                        : Icons.bookmark_add_outlined,
                    size: 20,
                  ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _editingSavedRoute ? 'Update route' : 'Save route',
                      maxLines: 1,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF526FD1),
                    side: const BorderSide(color: Color(0xFF526FD1)),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // CREATE RIDE
            Expanded(
              flex: 3,
              child: SizedBox(
                height: compact ? 48 : 56,
                child: FilledButton.icon(
                  onPressed: !_allSelected || _saving ? null : _createRide,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF526FD1),
                    disabledBackgroundColor: const Color(0xFFD5DCEC),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                    elevation: 0,
                  ),
                  icon: _creating
                      ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                      : const Icon(Icons.add_road_rounded, size: 20),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _creating ? 'Creating ride...' : 'Create Ride',
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),

        // Explains why Create Ride is disabled.
        if (!_allSelected && !compact) ...[
          const SizedBox(height: 12),
          Text(
            _missingText(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              color: Color(0xFF8993A7),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );

    // Header and fields scroll only if space really runs out; the buttons are
    // pinned at the bottom so they are always visible and tappable.
    return _glassPanel(
      padding: compact
          ? const EdgeInsets.fromLTRB(18, 12, 18, 12)
          : const EdgeInsets.fromLTRB(18, 16, 18, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: SingleChildScrollView(child: top)),
          footer,
        ],
      ),
    );
  }

  // Gives the panel a bounded height and decides whether to use the compact
  // variant. The panel never scales.
  Widget _fittedPanel({required double maxW, required double maxH}) {
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
    final compact = keyboardOpen || maxH < 340;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxW,
        // Lower minimum so short landscape screens with the keyboard open do
        // not overflow.
        maxHeight: math.max(120.0, maxH),
      ),
      child: _locationPanel(compact: compact),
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

  // -------------------------------------------------------------------------
  // MAP + OVERLAYS (no bottom panel here, so it works in both layouts)
  // -------------------------------------------------------------------------

  Widget _mapStack() {
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight;
      final w = c.maxWidth;

      // Route fitting follows the real size of the map area.
      _mapPadding = EdgeInsets.fromLTRB(
        math.min(50.0, w * 0.12),
        math.min(80.0, h * 0.25),
        math.min(70.0, w * 0.15),
        math.min(50.0, h * 0.15),
      );

      // Very short map (keyboard open, small phone): hide the buttons instead
      // of letting them overlap. Short map: buttons use two columns, and the
      // hint leaves room for both.
      final showControls = h >= 130;
      final twoColumns = h < 200;

      return Stack(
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
                    for (final field in _RideField.values)
                      if (_pointOf(field) != null) _buildMarker(field),
                  ],
                ),
                const SimpleAttributionWidget(
                  source: Text('OpenStreetMap contributors'),
                ),
              ],
            ),
          ),

          // MAP CONTROLS: a vertical Wrap flows into a second column on short
          // maps instead of overflowing.
          if (showControls)
            Positioned(
              top: 16,
              right: 16,
              bottom: 16,
              child: Wrap(
                direction: Axis.vertical,
                textDirection: TextDirection.rtl,
                spacing: 9,
                runSpacing: 9,
                children: [
                  _mapControl(
                    icon: Icons.my_location_rounded,
                    onTap: _useCurrentLocation,
                  ),
                  _mapControl(
                    icon: Icons.add_rounded,
                    onTap: () => _mapController.move(
                      _mapController.camera.center,
                      _mapController.camera.zoom + 1,
                    ),
                  ),
                  _mapControl(
                    icon: Icons.remove_rounded,
                    onTap: () => _mapController.move(
                      _mapController.camera.center,
                      _mapController.camera.zoom - 1,
                    ),
                  ),
                ],
              ),
            ),

          // MAP SELECTION HINT (hidden while typing to save space)
          if ((!_allSelected || _target != null) && !keyboardOpen)
            Positioned(
              top: 16,
              left: 16,
              right: twoColumns ? 130 : 75,
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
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
                            _statusText(),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF52607A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // CURRENT LOCATION LOADING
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
      );
    });
  }

  // -------------------------------------------------------------------------
  // MAIN SCREEN
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Blocks the system back gesture while saving or creating.
      canPop: !_saving,
      child: MediaQuery.withClampedTextScaling(
        minScaleFactor: 0.9,
        maxScaleFactor: 1.3,
        child: Scaffold(
          backgroundColor: const Color(0xFFF4F6FC),
          appBar: AppBar(
            backgroundColor: const Color(0xFFF7F8FC),
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              onPressed: _saving
                  ? null
                  : () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  Navigator.of(context).maybePop();
                }
              },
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
          // Keeps the panel clear of the gesture bar and landscape notches.
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              // FIX: the parameter is `_`, not `context`, so the code below
              // uses the State's context. The inner context sits inside the
              // Scaffold, which has already shrunk the body for the keyboard,
              // so viewInsets.bottom was always 0 there.
              builder: (_, box) {
                final wide = box.maxWidth >= _wideBreakpoint &&
                    box.maxHeight >= _wideMinHeight;
                final keyboardOpen =
                    MediaQuery.of(context).viewInsets.bottom > 0;

                final map = KeyedSubtree(key: _mapKey, child: _mapStack());

                // WIDE (tablet, web, tall landscape):
                // panel in its own column beside the map, nothing overlaps.
                if (wide) {
                  final panelW = (box.maxWidth * 0.36).clamp(340.0, 440.0);

                  return Row(
                    children: [
                      SizedBox(
                        width: panelW,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: _fittedPanel(
                              maxW: panelW - 24,
                              maxH: box.maxHeight - 24,
                            ),
                          ),
                        ),
                      ),
                      Expanded(child: map),
                    ],
                  );
                }

                // NARROW (portrait phones, split-screen, short landscape):
                // map on top, panel underneath.
                final bodyH = box.maxHeight;

                // Keyboard open: the panel takes almost everything and leaves
                // a small map strip (about 70px, never 0, so FlutterMap
                // always has a valid size).
                final panelMax = keyboardOpen
                    ? bodyH - 70
                    : math.max(bodyH * 0.5, bodyH - 190);

                return Column(
                  children: [
                    Expanded(child: map),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                      child: _fittedPanel(
                        maxW: box.maxWidth - 24,
                        maxH: panelMax - 20,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}