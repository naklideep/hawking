
import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

const String inviteBase = 'pubsubride://app';
const int defaultMaxMembers = 4;

LatLng toLatLng(GeoPoint point) {
  return LatLng(point.latitude, point.longitude);
}

GeoPoint toGeo(LatLng point) {
  return GeoPoint(point.latitude, point.longitude);
}

class RideService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get rides =>
      _firestore.collection('rides');

  // Fetch the actual road route from OSRM.
  Future<List<LatLng>?> fetchRoute(
      LatLng start,
      LatLng end,
      ) async {
    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
            '${start.longitude},${start.latitude};'
            '${end.longitude},${end.latitude}'
            '?overview=full&geometries=geojson',
      );

      final response = await http.get(url).timeout(
        const Duration(seconds: 12),
      );

      if (response.statusCode != 200) {
        debugPrint('OSRM HTTP error: ${response.statusCode}');
        return null;
      }

      final result = jsonDecode(response.body) as Map<String, dynamic>;

      if (result['code'] != 'Ok') {
        debugPrint('OSRM route error: ${result['code']}');
        return null;
      }

      final routes = result['routes'] as List?;

      if (routes == null || routes.isEmpty) {
        return null;
      }

      final coordinates =
      routes.first['geometry']['coordinates'] as List;

      if (coordinates.isEmpty) {
        return null;
      }

      // Reduce route points to approximately 500.
      final step = (coordinates.length / 500)
          .ceil()
          .clamp(1, 100000);

      final points = <LatLng>[];

      for (var i = 0; i < coordinates.length; i += step) {
        points.add(
          LatLng(
            (coordinates[i][1] as num).toDouble(),
            (coordinates[i][0] as num).toDouble(),
          ),
        );
      }

      // Always include the final destination.
      final last = coordinates.last;

      final destination = LatLng(
        (last[1] as num).toDouble(),
        (last[0] as num).toDouble(),
      );

      if (points.isEmpty || points.last != destination) {
        points.add(destination);
      }

      return points;
    } catch (e) {
      debugPrint('OSRM route calculation failed: $e');
      return null;
    }
  }

  // Calculate and update the route in the background.
  Future<void> _updateRouteInBackground(
      String rideId,
      LatLng start,
      LatLng end,
      ) async {
    try {
      debugPrint('RIDE: Background route calculation started');

      final roadRoute = await fetchRoute(start, end);

      if (roadRoute == null) {
        debugPrint('RIDE: Road route unavailable. Keeping fallback.');
        return;
      }

      await rides.doc(rideId).update({
        'route': roadRoute.map(toGeo).toList(),
      });

      debugPrint('RIDE: Background route updated successfully');
    } catch (e) {
      // The ride has already been created.
      // A route failure must not undo ride creation.
      debugPrint('RIDE: Background route update failed: $e');
    }
  }

  // Create ride immediately, then calculate road route separately.
  Future<String> createRide(
      String uid,
      String title,
      LatLng start,
      LatLng end,
      ) async {
    if (uid
        .trim()
        .isEmpty) {
      throw Exception('You must be logged in to create a ride.');
    }

    debugPrint('RIDE: Saving ride immediately');

    // Temporary straight-line route.
    final fallbackRoute = [start, end];

    final rideData = {
      'title': title
          .trim()
          .isEmpty ? 'My ride' : title.trim(),
      'driverId': uid,
      'memberIds': [uid],
      'start': toGeo(start),
      'end': toGeo(end),
      'route': fallbackRoute.map(toGeo).toList(),
      'active': true,
      'maxMembers': defaultMaxMembers,
      'createdAt': FieldValue.serverTimestamp(),
    };

    // Measure only the Firestore save duration.
    final stopwatch = Stopwatch()..start();

    debugPrint('RIDE: Starting Firestore save');

    try {
      final doc = await rides.add(rideData);

      stopwatch.stop();

      debugPrint(
        'RIDE: Firestore save completed in '
            '${stopwatch.elapsedMilliseconds} ms',
      );

      debugPrint('RIDE: Created successfully: ${doc.id}');

      unawaited(
        _updateRouteInBackground(doc.id, start, end),
      );

      return doc.id;
    } catch (e, stackTrace) {
      stopwatch.stop();

      debugPrint(
        'RIDE: Firestore save FAILED after '
            '${stopwatch.elapsedMilliseconds} ms',
      );

      debugPrint('RIDE ERROR: $e');
      debugPrint('RIDE STACK: $stackTrace');

      rethrow;
    }
  }

  // Join an active ride safely.
  Future<void> join(String rideId, String uid) async {
    if (rideId.trim().isEmpty || uid.trim().isEmpty) {
      throw Exception('Invalid ride or user.');
    }

    final rideRef = rides.doc(rideId);

    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(rideRef);

      if (!snapshot.exists) {
        throw Exception('This ride does not exist.');
      }

      final data = snapshot.data()!;

      if (data['active'] != true) {
        throw Exception('This ride has already ended.');
      }

      final driverId = data['driverId'] as String?;

      final members = List<String>.from(
        data['memberIds'] ?? [],
      );

      final maxMembers =
          (data['maxMembers'] as num?)?.toInt() ??
              defaultMaxMembers;

      if (driverId == uid || members.contains(uid)) {
        return;
      }

      if (members.length >= maxMembers) {
        throw Exception('Sorry, this ride is full.');
      }

      transaction.update(rideRef, {
        'memberIds': [...members, uid],
      });
    });
  }

  // End a ride.
  Future<void> endRide(String rideId) async {
    await rides.doc(rideId).update({
      'active': false,
      'endedAt': FieldValue.serverTimestamp(),
    });
  }

  String getInviteLink(String rideId) {
    return '$inviteBase/join/$rideId';
  }
}


