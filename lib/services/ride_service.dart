import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/join_request_model.dart'; // adjust path if needed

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

  // Must match the collection name used in firestore.rules.
  CollectionReference<Map<String, dynamic>> get joinRequests =>
      _firestore.collection('rideJoinRequests');

  // ---------------------------------------------------------------------------
  // ROUTE
  // ---------------------------------------------------------------------------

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

      // Rules allow at most 500 route points.
      if (points.length > 500) {
        points.removeRange(499, points.length - 1);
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

  // ---------------------------------------------------------------------------
  // DRIVER: CREATE / END RIDE
  // ---------------------------------------------------------------------------

  // Create ride immediately, then calculate road route separately.
  Future<String> createRide(
      String uid,
      String title,
      LatLng start,
      LatLng end, {
        required LatLng pickup,
        required String vehicleName,
        required String vehicleNumber,
        required int seats,
      }) async {
    if (uid.trim().isEmpty) {
      throw Exception('You must be logged in to create a ride.');
    }
    if (vehicleName.trim().isEmpty || vehicleNumber.trim().isEmpty) {
      throw Exception('Please enter the vehicle details.');
    }
    if (seats < 1 || seats > 7) {
      throw Exception('Seats must be between 1 and 7.');
    }

    debugPrint('RIDE: Saving ride immediately');

    // Temporary straight-line route.
    final fallbackRoute = [start, end];

    final rideData = {
      'title': title.trim().isEmpty ? 'My ride' : title.trim(),
      'driverId': uid,
      'memberIds': [uid],
      'start': toGeo(start),
      'end': toGeo(end),
      'route': fallbackRoute.map(toGeo).toList(),
      'active': true,
      // Passenger seats offered by the driver; the driver also counts as
      // a member, so the member limit is seats + 1.
      'seats': seats,
      'maxMembers': seats + 1,
      // One common pickup point set by the driver.
      'pickup': toGeo(pickup),
      'vehicleName': vehicleName.trim(),
      'vehicleNumber': vehicleNumber.trim().toUpperCase(),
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

  // End a ride.
  Future<void> endRide(String rideId) async {
    await rides.doc(rideId).update({
      'active': false,
      'endedAt': FieldValue.serverTimestamp(),
    });
  }

  // ---------------------------------------------------------------------------
  // PASSENGER: BROWSE RIDES AND SEND REQUESTS
  // ---------------------------------------------------------------------------

  String _requestId(String rideId, String uid) => '${rideId}_$uid';

  // All active rides, newest first. Sorted on the client so no
  // composite index is needed.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> availableRides() {
    return rides.where('active', isEqualTo: true).snapshots().map((snap) {
      final docs = snap.docs.toList();

      docs.sort((a, b) {
        final at =
            (a.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
        final bt =
            (b.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
        return bt.compareTo(at);
      });

      return docs;
    });
  }

  // The current passenger's requests as {rideId: status}.
  Stream<Map<String, String>> myRequestStatuses(String uid) {
    return joinRequests
        .where('requesterId', isEqualTo: uid)
        .snapshots()
        .map((snap) {
      return {
        for (final d in snap.docs)
          (d.data()['rideId'] ?? '').toString():
          (d.data()['status'] ?? 'pending').toString(),
      };
    });
  }

  // Passenger sends a request to the driver.
  Future<void> sendRideRequest({
    required String rideId,
    required String uid,
    required String name,
  }) async {
    if (rideId.trim().isEmpty || uid.trim().isEmpty) {
      throw Exception('Invalid ride or user.');
    }

    final rideSnap = await rides.doc(rideId).get();
    if (!rideSnap.exists) throw Exception('This ride does not exist.');

    final ride = rideSnap.data()!;
    if (ride['active'] != true) {
      throw Exception('This ride has already ended.');
    }

    final members = List<String>.from(ride['memberIds'] ?? []);
    final maxMembers =
        (ride['maxMembers'] as num?)?.toInt() ?? defaultMaxMembers;

    if (members.contains(uid)) {
      throw Exception('You are already part of this ride.');
    }
    if (members.length >= maxMembers) {
      throw Exception('Sorry, this ride is full.');
    }

    final ref = joinRequests.doc(_requestId(rideId, uid));
    final existing = await ref.get();
    if (existing.exists && existing.data()?['status'] == 'pending') {
      throw Exception('You already sent a request for this ride.');
    }

    // Creates a new request, or re-sends one that was rejected
    // (or approved earlier and then left / was removed).
    await ref.set({
      'rideId': rideId,
      'rideTitle': (ride['title'] ?? 'Ride').toString(),
      'driverId': (ride['driverId'] ?? '').toString(),
      'requesterId': uid,
      'requesterName': name,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // ---------------------------------------------------------------------------
  // DRIVER: REVIEW REQUESTS
  // ---------------------------------------------------------------------------

  // Pending requests for one ride. Includes driverId so the query is
  // provably allowed by the security rules.
  Stream<List<JoinRequestModel>> pendingRequests(
      String rideId,
      String driverId,
      ) {
    return joinRequests
        .where('rideId', isEqualTo: rideId)
        .where('driverId', isEqualTo: driverId)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snap) {
      final list = snap.docs.map((d) {
        final m = d.data();

        return JoinRequestModel(
          id: d.id,
          userId: (m['requesterId'] ?? '').toString(),
          userName: (m['requesterName'] ?? '').toString(),
          userEmail: '',
          targetType: 'ride',
          targetId: (m['rideId'] ?? '').toString(),
          targetName: (m['rideTitle'] ?? '').toString(),
          ownerId: (m['driverId'] ?? '').toString(),
          direction: 'request',
          createdAt: (m['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        );
      }).toList();

      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return list;
    });
  }

  // Driver approves: add member and mark request approved, atomically.

  // Driver approves: add member and initialize attendance atomically.
  Future<void> approveRequest(
      JoinRequestModel request,
      String rideId,
      String driverId,
      ) async {
    final rideRef = rides.doc(rideId);
    final requestRef = joinRequests.doc(request.id);
    final attendanceRef =
    rideRef.collection('attendance').doc(request.userId);

    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(rideRef);

      if (!snap.exists) {
        throw Exception('This ride does not exist.');
      }

      final data = snap.data()!;

      if (data['active'] != true) {
        throw Exception('This ride has already ended.');
      }

      final members = List<String>.from(data['memberIds'] ?? []);
      final maxMembers =
          (data['maxMembers'] as num?)?.toInt() ?? defaultMaxMembers;

      if (!members.contains(request.userId)) {
        if (members.length >= maxMembers) {
          throw Exception('The ride is full.');
        }

        // Add passenger to ride.
        tx.update(rideRef, {
          'memberIds': [...members, request.userId],
        });

        // New passenger starts as PRESENT.
        tx.set(attendanceRef, {
          'status': 'present',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      // Mark request as approved.
      tx.update(requestRef, {
        'status': 'approved',
        'respondedAt': FieldValue.serverTimestamp(),
      });
    });
  }


  // Driver declines.
  Future<void> rejectRequest(
      JoinRequestModel request,
      String driverId,
      ) {
    return joinRequests.doc(request.id).update({
      'status': 'rejected',
      'respondedAt': FieldValue.serverTimestamp(),
    });
  }

  // ---------------------------------------------------------------------------
  // PICKUPS & NOTIFICATIONS
  // ---------------------------------------------------------------------------

  // The driver is this close to the pickup point -> notify passengers.
  static const double nearbyMeters = 500;

  // 'pickup_nearby' goes from the driver to one passenger.
  Future<void> sendPickupNearby({
    required String rideId,
    required String driverId,
    required String passengerId,
    required double meters,
  }) {
    return rides.doc(rideId).collection('notifications').add({
      'type': 'pickup_nearby',
      'recipientId': passengerId,
      'senderId': driverId,
      'passengerId': passengerId,
      'message':
      'Your driver is about ${meters.round()} m from the pickup point.',
      'distanceMeters': meters.round(),
      'createdAt': FieldValue.serverTimestamp(),
      'read': false,
    });
  }

  // Marks all of the user's unread notifications as read.
  Future<void> markNotificationsRead(String rideId, String uid) async {
    final ride = rides.doc(rideId);

    final snap = await ride
        .collection('notifications')
        .where('recipientId', isEqualTo: uid)
        .where('read', isEqualTo: false)
        .get();

    if (snap.docs.isEmpty) return;

    final batch = _firestore.batch();
    for (final doc in snap.docs) {
      batch.update(doc.reference, {'read': true});
    }
    await batch.commit();
  }
}