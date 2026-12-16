import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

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

// Calculates the shortest distance from a point to a route.
double distanceToRouteMeters(LatLng point, List<LatLng> route) {
  if (route.length < 2) {
    return double.infinity;
  }

  const earthRadius = 6371000.0;

  final referenceLat = point.latitude * math.pi / 180.0;
  final cosLat = math.cos(referenceLat);

  double x(double longitude) {
    return earthRadius * longitude * math.pi / 180.0 * cosLat;
  }

  double y(double latitude) {
    return earthRadius * latitude * math.pi / 180.0;
  }

  final px = x(point.longitude);
  final py = y(point.latitude);

  var minimumDistance = double.infinity;

  for (var i = 0; i < route.length - 1; i++) {
    final ax = x(route[i].longitude);
    final ay = y(route[i].latitude);

    final bx = x(route[i + 1].longitude);
    final by = y(route[i + 1].latitude);

    final dx = bx - ax;
    final dy = by - ay;

    final lengthSquared = dx * dx + dy * dy;

    final t = lengthSquared == 0
        ? 0.0
        : (((px - ax) * dx + (py - ay) * dy) / lengthSquared).clamp(0.0, 1.0);

    final nearestX = ax + t * dx;
    final nearestY = ay + t * dy;

    final distance = math.sqrt(
      math.pow(px - nearestX, 2) + math.pow(py - nearestY, 2),
    );

    if (distance < minimumDistance) {
      minimumDistance = distance;
    }
  }

  return minimumDistance;
}

class RideService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get rides =>
      _firestore.collection('rides');

  CollectionReference<Map<String, dynamic>> get invitations =>
      _firestore.collection('rideInvitations');

  CollectionReference<Map<String, dynamic>> get joinRequests =>
      _firestore.collection('rideJoinRequests');

  // Fetch the actual road route from OSRM.
  Future<List<LatLng>?> fetchRoute(LatLng start, LatLng end) async {
    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${start.longitude},${start.latitude};'
        '${end.longitude},${end.latitude}'
        '?overview=full&geometries=geojson',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 12));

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

      final coordinates = routes.first['geometry']['coordinates'] as List;

      if (coordinates.isEmpty) {
        return null;
      }

      // Reduce route points to approximately 500.
      final step = (coordinates.length / 500).ceil().clamp(1, 100000);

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

      await rides.doc(rideId).update({'route': roadRoute.map(toGeo).toList()});

      debugPrint('RIDE: Background route updated successfully');
    } catch (e) {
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
    if (uid.trim().isEmpty) {
      throw Exception('You must be logged in to create a ride.');
    }

    debugPrint('RIDE: Saving ride immediately');

    final fallbackRoute = [start, end];

    final rideData = {
      'title': title.trim().isEmpty ? 'My ride' : title.trim(),
      'driverId': uid,
      'memberIds': [uid],
      'start': toGeo(start),
      'end': toGeo(end),
      'route': fallbackRoute.map(toGeo).toList(),
      'active': true,
      'maxMembers': defaultMaxMembers,
      'createdAt': FieldValue.serverTimestamp(),
    };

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

      unawaited(_updateRouteInBackground(doc.id, start, end));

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

  // Create a pickup notification exactly once per pickup version.
  Future<void> createPickupNotification({
    required String rideId,
    required String type,
    required String recipientId,
    required String senderId,
    required String passengerId,
    required String message,
    required double distanceMeters,
    required int pickupVersion,
  }) async {
    if (type != 'pickup_nearby' && type != 'pickup_off_route') {
      throw ArgumentError('Invalid pickup notification type');
    }

    final rideRef = rides.doc(rideId);

    final notificationId = '${type}_${passengerId}_$pickupVersion';

    final notificationRef = rideRef
        .collection('notifications')
        .doc(notificationId);

    await _firestore.runTransaction((transaction) async {
      final rideSnapshot = await transaction.get(rideRef);

      if (!rideSnapshot.exists) return;

      final rideData = rideSnapshot.data()!;

      final members = List<String>.from(rideData['memberIds'] ?? []);

      if (rideData['active'] != true ||
          !members.contains(senderId) ||
          !members.contains(recipientId)) {
        return;
      }

      final driverId = rideData['driverId'];

      if (type == 'pickup_nearby') {
        if (senderId != driverId || recipientId != passengerId) {
          return;
        }
      } else {
        if (senderId != passengerId || recipientId != driverId) {
          return;
        }
      }

      final existingNotification = await transaction.get(notificationRef);

      if (existingNotification.exists) return;

      transaction.set(notificationRef, {
        'type': type,
        'recipientId': recipientId,
        'senderId': senderId,
        'passengerId': passengerId,
        'message': message,
        'distanceMeters': distanceMeters,
        'createdAt': FieldValue.serverTimestamp(),
        'read': false,
      });
    });
  }

  // Deterministic IDs allow Firestore rules to verify approvals.
  String _approvalDocumentId(String rideId, String uid) {
    return '${rideId}_$uid';
  }

  Future<String> _getDisplayName(String uid) async {
    final profile = await _firestore
        .collection('publicProfiles')
        .doc(uid)
        .get();

    final name = profile.data()?['displayName']?.toString().trim();

    if (name == null || name.isEmpty) {
      return 'Passenger';
    }

    return name;
  }

  // Driver sends an invitation to a registered user.
  Future<void> sendInvitation({
    required String rideId,
    required String driverId,
    required String driverName,
    required String recipientId,
    required String recipientName,
  }) async {
    if (rideId.trim().isEmpty ||
        driverId.trim().isEmpty ||
        recipientId.trim().isEmpty ||
        driverId == recipientId) {
      throw Exception('Invalid invitation details.');
    }

    final rideRef = rides.doc(rideId);

    final invitationRef = invitations.doc(
      _approvalDocumentId(rideId, recipientId),
    );

    await _firestore.runTransaction((transaction) async {
      final rideSnapshot = await transaction.get(rideRef);
      final invitationSnapshot = await transaction.get(invitationRef);

      if (!rideSnapshot.exists) {
        throw Exception('This ride does not exist.');
      }

      final ride = rideSnapshot.data()!;

      if (ride['driverId'] != driverId) {
        throw Exception('Only the driver can invite passengers.');
      }

      if (ride['active'] != true) {
        throw Exception('This ride has already ended.');
      }

      final members = List<String>.from(ride['memberIds'] ?? []);

      if (members.contains(recipientId)) {
        throw Exception('This user is already in the ride.');
      }

      final maxMembers =
          (ride['maxMembers'] as num?)?.toInt() ?? defaultMaxMembers;

      if (members.length >= maxMembers) {
        throw Exception('Sorry, this ride is full.');
      }

      if (invitationSnapshot.exists &&
          invitationSnapshot.data()?['status'] == 'pending') {
        throw Exception('An invitation is already pending for this user.');
      }

      transaction.set(invitationRef, {
        'rideId': rideId,
        'rideTitle': ride['title'] ?? 'Ride',
        'driverId': driverId,
        'driverName': driverName,
        'recipientId': recipientId,
        'recipientName': recipientName,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // Passenger accepts or declines a driver invitation.
  Future<void> respondToInvitation({
    required String rideId,
    required String uid,
    required bool accept,
  }) async {
    final invitationRef = invitations.doc(_approvalDocumentId(rideId, uid));

    final rideRef = rides.doc(rideId);

    await _firestore.runTransaction((transaction) async {
      final invitationSnapshot = await transaction.get(invitationRef);

      final rideSnapshot = await transaction.get(rideRef);

      if (!invitationSnapshot.exists) {
        throw Exception('Invitation not found.');
      }

      if (!rideSnapshot.exists) {
        throw Exception('This ride no longer exists.');
      }

      final invitation = invitationSnapshot.data()!;
      final ride = rideSnapshot.data()!;

      if (invitation['recipientId'] != uid || invitation['rideId'] != rideId) {
        throw Exception('This invitation is not for your account.');
      }

      if (invitation['status'] != 'pending') {
        throw Exception('This invitation has already been answered.');
      }

      if (!accept) {
        transaction.update(invitationRef, {
          'status': 'declined',
          'respondedAt': FieldValue.serverTimestamp(),
        });
        return;
      }

      if (ride['active'] != true) {
        throw Exception('This ride has already ended.');
      }

      final members = List<String>.from(ride['memberIds'] ?? []);

      final maxMembers =
          (ride['maxMembers'] as num?)?.toInt() ?? defaultMaxMembers;

      if (members.contains(uid)) {
        throw Exception('You are already a member of this ride.');
      }

      if (members.length >= maxMembers) {
        throw Exception('Sorry, this ride is full.');
      }

      transaction.update(invitationRef, {
        'status': 'accepted',
        'respondedAt': FieldValue.serverTimestamp(),
      });

      transaction.update(rideRef, {
        'memberIds': [...members, uid],
      });
    });
  }

  // Passenger requests to join using a Ride ID or invitation link.
  Future<void> join(String rideId, String uid) async {
    if (rideId.trim().isEmpty || uid.trim().isEmpty) {
      throw Exception('Invalid ride or user.');
    }

    final rideRef = rides.doc(rideId);
    final requesterName = await _getDisplayName(uid);

    await _firestore.runTransaction((transaction) async {
      final rideSnapshot = await transaction.get(rideRef);

      if (!rideSnapshot.exists) {
        throw Exception('This ride does not exist.');
      }

      final ride = rideSnapshot.data()!;

      if (ride['active'] != true) {
        throw Exception('This ride has already ended.');
      }

      final driverId = ride['driverId'] as String?;

      final members = List<String>.from(ride['memberIds'] ?? []);

      if (driverId == uid || members.contains(uid)) {
        throw Exception('You are already part of this ride.');
      }

      final maxMembers =
          (ride['maxMembers'] as num?)?.toInt() ?? defaultMaxMembers;

      if (members.length >= maxMembers) {
        throw Exception('Sorry, this ride is full.');
      }

      final requestRef = joinRequests.doc(_approvalDocumentId(rideId, uid));

      final requestSnapshot = await transaction.get(requestRef);

      if (requestSnapshot.exists &&
          requestSnapshot.data()?['status'] == 'pending') {
        throw Exception('You already have a pending request for this ride.');
      }

      transaction.set(requestRef, {
        'rideId': rideId,
        'rideTitle': ride['title'] ?? 'Ride',
        'driverId': driverId,
        'requesterId': uid,
        'requesterName': requesterName,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // Driver approves or rejects a passenger's join request.
  Future<void> respondToJoinRequest({
    required String rideId,
    required String uid,
    required bool approve,
  }) async {
    final requestRef = joinRequests.doc(_approvalDocumentId(rideId, uid));

    final rideRef = rides.doc(rideId);

    await _firestore.runTransaction((transaction) async {
      final requestSnapshot = await transaction.get(requestRef);
      final rideSnapshot = await transaction.get(rideRef);

      if (!requestSnapshot.exists) {
        throw Exception('Join request not found.');
      }

      if (!rideSnapshot.exists) {
        throw Exception('This ride no longer exists.');
      }

      final request = requestSnapshot.data()!;
      final ride = rideSnapshot.data()!;

      if (request['requesterId'] != uid || request['rideId'] != rideId) {
        throw Exception('Invalid join request.');
      }

      if (request['status'] != 'pending') {
        throw Exception('This request has already been answered.');
      }

      if (ride['driverId'] != request['driverId']) {
        throw Exception('Ride driver information does not match.');
      }

      if (!approve) {
        transaction.update(requestRef, {
          'status': 'rejected',
          'respondedAt': FieldValue.serverTimestamp(),
        });
        return;
      }

      if (ride['active'] != true) {
        throw Exception('This ride has already ended.');
      }

      final members = List<String>.from(ride['memberIds'] ?? []);

      final maxMembers =
          (ride['maxMembers'] as num?)?.toInt() ?? defaultMaxMembers;

      if (members.contains(uid)) {
        throw Exception('This user is already in the ride.');
      }

      if (members.length >= maxMembers) {
        throw Exception('Sorry, this ride is full.');
      }

      transaction.update(requestRef, {
        'status': 'approved',
        'respondedAt': FieldValue.serverTimestamp(),
      });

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
