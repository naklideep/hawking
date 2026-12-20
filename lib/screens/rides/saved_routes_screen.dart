
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';

class SavedRoutesScreen extends StatefulWidget {
  const SavedRoutesScreen({super.key});

  @override
  State<SavedRoutesScreen> createState() => _SavedRoutesScreenState();
}

class _SavedRoutesScreenState extends State<SavedRoutesScreen> {
  final RideService _rideService = RideService();

  String get _uid => context.read<AuthProvider>().userModel!.uid;

  String _locationName(dynamic value) {
    if (value is GeoPoint) {
      return '${value.latitude.toStringAsFixed(5)}, '
          '${value.longitude.toStringAsFixed(5)}';
    }

    return 'Unknown location';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // DELETE ROUTE
  // ---------------------------------------------------------------------------

  Future<void> _deleteRoute(
      String routeId,
      String routeName,
      ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete saved route?'),
        content: Text(
          'Are you sure you want to delete "$routeName"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    try {
      await _rideService.deleteSavedRoute(
        uid: _uid,
        routeId: routeId,
      );

      if (!mounted) return;

      _showMessage('Route deleted successfully.');
    } catch (e) {
      if (!mounted) return;

      _showMessage('Could not delete route: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // REUSE ROUTE
  // ---------------------------------------------------------------------------

  void _useRoute(
      String routeId,
      Map<String, dynamic> data,
      ) {
    context.push(
      '/create-ride',
      extra: {
        'savedRouteId': routeId,
        'name': data['name']?.toString() ?? 'My saved route',
        'start': data['start'],
        'end': data['end'],
        'pickup': data['pickup'],
        'mode': 'reuse',
      },
    );
  }

  // ---------------------------------------------------------------------------
  // EDIT ROUTE
  // ---------------------------------------------------------------------------

  void _editRoute(
      String routeId,
      Map<String, dynamic> data,
      ) {
    context.push(
      '/create-ride',
      extra: {
        'savedRouteId': routeId,
        'name': data['name']?.toString() ?? 'My saved route',
        'start': data['start'],
        'end': data['end'],
        'pickup': data['pickup'],
        'mode': 'edit',
      },
    );
  }

  // ---------------------------------------------------------------------------
  // LOCATION ROW
  // ---------------------------------------------------------------------------

  Widget _locationRow(
      IconData icon,
      String label,
      String location,
      Color color,
      ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  location,
                  style: const TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // ROUTE CARD
  // ---------------------------------------------------------------------------

  Widget _routeCard(
      String routeId,
      Map<String, dynamic> data,
      ) {
    final name = data['name'] as String? ?? 'Unnamed route';

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.bookmark,
                  color: Colors.amber,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Edit route',
                  onPressed: () => _editRoute(routeId, data),
                  icon: const Icon(
                    Icons.edit_outlined,
                    color: Colors.blue,
                  ),
                ),
                IconButton(
                  tooltip: 'Delete route',
                  onPressed: () => _deleteRoute(routeId, name),
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.red,
                  ),
                ),
              ],
            ),

            const Divider(height: 24),

            _locationRow(
              Icons.trip_origin,
              'START',
              _locationName(data['start']),
              Colors.green,
            ),

            _locationRow(
              Icons.location_on,
              'DESTINATION',
              _locationName(data['end']),
              Colors.red,
            ),

            _locationRow(
              Icons.person_pin_circle,
              'PICKUP',
              _locationName(data['pickup']),
              Colors.blue,
            ),

            const SizedBox(height: 8),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _useRoute(routeId, data),
                icon: const Icon(Icons.edit_road),
                label: const Text('Use this route'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF526FD1),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SCREEN
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved Routes'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _rideService.watchSavedRoutes(_uid),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Unable to load saved routes.\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final documents = snapshot.data?.docs ?? [];

          if (documents.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.route,
                      size: 70,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'No saved routes yet',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Save a route when creating a ride, '
                          'and it will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: documents.length,
            itemBuilder: (context, index) {
              final document = documents[index];

              return _routeCard(
                document.id,
                document.data(),
              );
            },
          );
        },
      ),
    );
  }
}
