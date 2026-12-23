import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/join_request_model.dart';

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

  CollectionReference<Map<String, dynamic>> get joinRequests =>
      _firestore.collection('rideJoinRequests');

  CollectionReference<Map<String, dynamic>> savedRoutes(String uid) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('savedRoutes');
  }

  CollectionReference<Map<String, dynamic>> _userNotifications(String uid) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('notifications');
  }

  // ---------------------------------------------------------------------------
  // ROUTE HELPERS
  // ---------------------------------------------------------------------------

  /// Converts route points to Firestore GeoPoints.
  /// Keeps at most 500 points and preserves both endpoints.
  List<GeoPoint> _convertRoutePoints(List<LatLng> route) {
    if (route.isEmpty) return [];

    if (route.length <= 500) {
      return route.map(toGeo).toList();
    }

    final sampled = <GeoPoint>[];
    const maxPoints = 500;

    for (var i = 0; i < maxPoints; i++) {
      final index = (i * (route.length - 1) / (maxPoints - 1)).round();

      sampled.add(toGeo(route[index]));
    }

    return sampled;
  }

  // ---------------------------------------------------------------------------
  // OSRM ROUTING
  // ---------------------------------------------------------------------------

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

      final response =
      await http.get(url).timeout(const Duration(seconds: 12));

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

      if (routes == null || routes.isEmpty) return null;

      final coordinates = routes.first['geometry']['coordinates'] as List;

      if (coordinates.isEmpty) return null;

      final points = <LatLng>[];

      for (final coordinate in coordinates) {
        points.add(
          LatLng(
            (coordinate[1] as num).toDouble(),
            (coordinate[0] as num).toDouble(),
          ),
        );
      }

      // Return a sampled route while preserving both endpoints.
      if (points.length <= 500) return points;

      final sampled = <LatLng>[];

      for (var i = 0; i < 500; i++) {
        final index = (i * (points.length - 1) / 499).round();

        sampled.add(points[index]);
      }

      return sampled;
    } catch (e) {
      debugPrint('OSRM route calculation failed: $e');
      return null;
    }
  }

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
        'route': _convertRoutePoints(roadRoute),
      });

      debugPrint('RIDE: Background route updated successfully');
    } catch (e) {
      debugPrint('RIDE: Background route update failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // SAVED ROUTES
  // ---------------------------------------------------------------------------

  Future<String> saveRoute({
    required String uid,
    required String name,
    required LatLng start,
    required LatLng end,
    required LatLng pickup,
    required List<LatLng> route,
  }) async {
    if (uid.trim().isEmpty) {
      throw Exception('You must be logged in.');
    }

    if (name.trim().isEmpty || name.trim().length > 60) {
      throw Exception('Route name must contain 1 to 60 characters.');
    }

    final doc = await savedRoutes(uid).add({
      'name': name.trim(),
      'start': toGeo(start),
      'end': toGeo(end),
      'pickup': toGeo(pickup),
      'route': _convertRoutePoints(route),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return doc.id;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchSavedRoutes(
      String uid,
      ) {
    return savedRoutes(uid)
        .orderBy('updatedAt', descending: true)
        .snapshots();
  }

  Future<void> updateSavedRoute({
    required String uid,
    required String routeId,
    required String name,
    required LatLng start,
    required LatLng end,
    required LatLng pickup,
    required List<LatLng> route,
  }) async {
    if (uid.trim().isEmpty || routeId.trim().isEmpty) {
      throw Exception('Invalid user or route.');
    }

    if (name.trim().isEmpty || name.trim().length > 60) {
      throw Exception('Route name must contain 1 to 60 characters.');
    }

    await savedRoutes(uid).doc(routeId).update({
      'name': name.trim(),
      'start': toGeo(start),
      'end': toGeo(end),
      'pickup': toGeo(pickup),
      'route': _convertRoutePoints(route),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteSavedRoute({
    required String uid,
    required String routeId,
  }) async {
    await savedRoutes(uid).doc(routeId).delete();
  }

  // ---------------------------------------------------------------------------
  // DRIVER: CREATE RIDE (optionally as a follow-up of a finished ride)
  // ---------------------------------------------------------------------------

  Future<String> createRide(
      String uid,
      String title,
      LatLng start,
      LatLng end, {
        required LatLng pickup,
        required String vehicleName,
        required String vehicleNumber,
        required int seats,
        String? previousRideId,
        bool carryOverMembers = false,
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

    final newRef = rides.doc();
    final cleanTitle = title.trim().isEmpty ? 'My ride' : title.trim();

    final stopwatch = Stopwatch()..start();

    try {
      await _firestore.runTransaction((tx) async {
        var carried = <String>[];
        String? groupId;

        // All reads first.
        if (previousRideId != null) {
          final prevRef = rides.doc(previousRideId);
          final prevSnap = await tx.get(prevRef);

          if (!prevSnap.exists) {
            throw Exception('Previous ride not found.');
          }

          final prev = prevSnap.data()!;

          if (prev['driverId'] != uid) {
            throw Exception('Only the driver can continue this ride.');
          }

          if (prev['active'] == true || prev['status'] != 'completed') {
            throw Exception('Only completed rides can have a return ride.');
          }

          if (prev['nextRideId'] != null) {
            throw Exception('A follow-up ride already exists.');
          }

          groupId = (prev['groupId'] ?? prevRef.id).toString();

          if (carryOverMembers) {
            carried = List<String>.from(prev['memberIds'] ?? [])
                .where((id) => id != uid)
                .toSet()
                .toList();

            if (carried.length > seats) {
              throw Exception(
                'Your previous ride has ${carried.length} passengers. '
                    'Please provide at least ${carried.length} passenger seats.',
              );
            }
          }

          tx.update(prevRef, {'nextRideId': newRef.id});
        }

        // Writes.
        tx.set(newRef, {
          'title': cleanTitle,
          'driverId': uid,
          'memberIds': [uid, ...carried],
          'start': toGeo(start),
          'end': toGeo(end),
          'route': [start, end].map(toGeo).toList(),
          'active': true,
          'seats': seats,
          'maxMembers': seats + 1,
          'pickup': toGeo(pickup),
          'vehicleName': vehicleName.trim(),
          'vehicleNumber': vehicleNumber.trim().toUpperCase(),
          'createdAt': FieldValue.serverTimestamp(),
          if (previousRideId != null) 'previousRideId': previousRideId,
          if (groupId != null) 'groupId': groupId,
        });

        for (final id in carried) {
          // 'unknown' so nobody is marked present for a trip they may skip.
          tx.set(newRef.collection('attendance').doc(id), {
            'status': 'unknown',
            'updatedAt': FieldValue.serverTimestamp(),
          });

          tx.set(_userNotifications(id).doc(), {
            'type': 'ride_continued',
            'recipientId': id,
            'senderId': uid,
            'rideId': newRef.id,
            'rideTitle': cleanTitle,
            'message': 'You were added to "$cleanTitle". '
                'Mark yourself present, or leave if you are not coming.',
            'read': false,
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
      });

      stopwatch.stop();
      debugPrint(
        'RIDE: Created ${newRef.id} in ${stopwatch.elapsedMilliseconds} ms',
      );

      unawaited(_updateRouteInBackground(newRef.id, start, end));

      return newRef.id;
    } catch (e, stackTrace) {
      stopwatch.stop();

      debugPrint('RIDE ERROR: $e');
      debugPrint('RIDE STACK: $stackTrace');

      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // DRIVER: COMPLETE / END RIDE
  // ---------------------------------------------------------------------------

  Future<void> completeRideAtDestination({
    required String rideId,
    required String driverId,
  }) async {
    final rideRef = rides.doc(rideId);

    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(rideRef);

      if (!snapshot.exists) {
        throw Exception('This ride does not exist.');
      }

      final data = snapshot.data()!;

      if (data['driverId'] != driverId) {
        throw Exception('Only the driver can complete this ride.');
      }

      if (data['active'] != true) return;

      transaction.update(rideRef, {
        'active': false,
        'status': 'completed',
        'completionReason': 'destination_reached',
        'completedAt': FieldValue.serverTimestamp(),
        'endedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> endRide(String rideId) async {
    await rides.doc(rideId).update({
      'active': false,
      'status': 'ended',
      'completionReason': 'manually_ended',
      'endedAt': FieldValue.serverTimestamp(),
    });
  }

  // ---------------------------------------------------------------------------
  // SUMMARY (call once the ride has finished; driver only)
  // ---------------------------------------------------------------------------

  Future<void> writeSummary(String rideId) async {
    final ref = rides.doc(rideId);
    final snap = await ref.get();
    if (!snap.exists) return;

    final d = snap.data()!;
    if (d['active'] == true) return;

    final attendance = await ref.collection('attendance').get();
    final present =
        attendance.docs.where((a) => a.data()['status'] == 'present').length;
    final absent =
        attendance.docs.where((a) => a.data()['status'] == 'absent').length;

    final messageCount =
        (await ref.collection('messages').count().get()).count ?? 0;

    // Distance along the stored route.
    const dist = Distance();
    final pts = [
      for (final p in (d['route'] as List? ?? []))
        if (p is GeoPoint) toLatLng(p),
    ];

    var meters = 0.0;
    for (var i = 1; i < pts.length; i++) {
      meters += dist.as(LengthUnit.Meter, pts[i - 1], pts[i]);
    }

    final created = (d['createdAt'] as Timestamp?)?.toDate();
    final ended =
    ((d['completedAt'] ?? d['endedAt']) as Timestamp?)?.toDate();

    await ref.collection('summary').doc('main').set({
      'status': d['status'],
      'completionReason': d['completionReason'],
      'distanceKm': double.parse((meters / 1000).toStringAsFixed(1)),
      'durationMinutes': (created != null && ended != null)
          ? ended.difference(created).inMinutes
          : null,
      'memberCount': (d['memberIds'] as List?)?.length ?? 0,
      'presentCount': present,
      'absentCount': absent,
      'messageCount': messageCount,
      'generatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ---------------------------------------------------------------------------
  // PASSENGER: BROWSE RIDES AND SEND REQUESTS
  // ---------------------------------------------------------------------------

  String _requestId(String rideId, String uid) => '${rideId}_$uid';

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  availableRides() {
    return rides.where('active', isEqualTo: true).snapshots().map(
          (snap) {
        final docs = snap.docs.toList();

        docs.sort((a, b) {
          final at = (a.data()['createdAt'] as Timestamp?)
              ?.millisecondsSinceEpoch ??
              0;

          final bt = (b.data()['createdAt'] as Timestamp?)
              ?.millisecondsSinceEpoch ??
              0;

          return bt.compareTo(at);
        });

        return docs;
      },
    );
  }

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

  /// A passenger can request any number of times: whenever the previous
  /// request was approved or rejected and they are not currently a member.
  Future<void> sendRideRequest({
    required String rideId,
    required String uid,
    required String name,
  }) async {
    if (rideId.trim().isEmpty || uid.trim().isEmpty) {
      throw Exception('Invalid ride or user.');
    }

    final rideSnap = await rides.doc(rideId).get();

    if (!rideSnap.exists) {
      throw Exception('This ride does not exist.');
    }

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

    final driverId = (ride['driverId'] ?? '').toString();
    final rideTitle = (ride['title'] ?? 'Ride').toString();
    final ref = joinRequests.doc(_requestId(rideId, uid));
    final existing = await ref.get();

    if (existing.exists) {
      final status = (existing.data()!['status'] ?? '').toString();

      if (status == 'pending') {
        throw Exception('You already sent a request for this ride.');
      }

      if (status != 'rejected' && status != 'approved') {
        throw Exception('This request cannot be sent again.');
      }
    }

    // The request and the driver's notification are saved together.
    final batch = _firestore.batch();

    if (!existing.exists) {
      batch.set(ref, {
        'rideId': rideId,
        'rideTitle': rideTitle,
        'driverId': driverId,
        'requesterId': uid,
        'requesterName': name,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
    } else {
      batch.update(ref, {
        'rideTitle': rideTitle,
        'requesterName': name,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'respondedAt': FieldValue.delete(),
      });
    }

    batch.set(_userNotifications(driverId).doc(), {
      'type': 'ride_join_request',
      'recipientId': driverId,
      'senderId': uid,
      'requesterId': uid,
      'requesterName': name,
      'rideId': rideId,
      'requestId': ref.id,
      'rideTitle': rideTitle,
      'message': '$name wants to join "$rideTitle".',
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }

  // ---------------------------------------------------------------------------
  // DRIVER: REVIEW REQUESTS
  // ---------------------------------------------------------------------------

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
          createdAt:
          (m['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        );
      }).toList();

      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));

      return list;
    });
  }

  Future<void> approveRequest(
      JoinRequestModel request,
      String rideId,
      String driverId,
      ) async {
    final rideRef = rides.doc(rideId);
    final requestRef = joinRequests.doc(request.id);
    final attendanceRef =
    rideRef.collection('attendance').doc(request.userId);
    final notificationRef = _userNotifications(request.userId).doc();

    await _firestore.runTransaction((tx) async {
      // All reads before any write.
      final snap = await tx.get(rideRef);
      final requestSnap = await tx.get(requestRef);

      if (!snap.exists) {
        throw Exception('This ride does not exist.');
      }

      if (requestSnap.data()?['status'] != 'pending') {
        throw Exception('This request has already been handled.');
      }

      final data = snap.data()!;

      if (data['driverId'] != driverId) {
        throw Exception('Only the driver can approve requests.');
      }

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

        tx.update(rideRef, {
          'memberIds': [...members, request.userId],
        });

        tx.set(attendanceRef, {
          'status': 'present',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      tx.update(requestRef, {
        'status': 'approved',
        'respondedAt': FieldValue.serverTimestamp(),
      });

      tx.set(notificationRef, {
        'type': 'ride_request_approved',
        'recipientId': request.userId,
        'senderId': driverId,
        'rideId': rideId,
        'requestId': request.id,
        'rideTitle': request.targetName,
        'message':
        'Your request to join "${request.targetName}" has been accepted.',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> rejectRequest(
      JoinRequestModel request,
      String driverId,
      ) async {
    final requestRef = joinRequests.doc(request.id);
    final notificationRef = _userNotifications(request.userId).doc();

    await _firestore.runTransaction((tx) async {
      final requestSnap = await tx.get(requestRef);

      if (!requestSnap.exists) {
        throw Exception('This ride request does not exist.');
      }

      final requestData = requestSnap.data()!;

      if (requestData['driverId'] != driverId) {
        throw Exception('Only the driver can reject requests.');
      }

      if (requestData['status'] != 'pending') {
        throw Exception('This request has already been handled.');
      }

      final rideTitle = requestData['rideTitle'] ?? request.targetName;

      tx.update(requestRef, {
        'status': 'rejected',
        'respondedAt': FieldValue.serverTimestamp(),
      });

      tx.set(notificationRef, {
        'type': 'ride_request_rejected',
        'recipientId': request.userId,
        'senderId': driverId,
        'rideId': requestData['rideId'],
        'requestId': request.id,
        'rideTitle': rideTitle,
        'message': 'Your request to join "$rideTitle" was rejected.',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // ---------------------------------------------------------------------------
  // PICKUPS & NOTIFICATIONS
  // ---------------------------------------------------------------------------

  static const double nearbyMeters = 500;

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

  Future<void> sendPickupArrived({
    required String rideId,
    required String driverId,
    required String passengerId,
  }) {
    return rides.doc(rideId).collection('notifications').add({
      'type': 'pickup_arrived',
      'recipientId': passengerId,
      'senderId': driverId,
      'passengerId': passengerId,
      'message':
      'Your driver has reached the pickup point. Please get ready!',
      'createdAt': FieldValue.serverTimestamp(),
      'read': false,
    });
  }

  Future<void> markNotificationsRead(
      String rideId,
      String uid,
      ) async {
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