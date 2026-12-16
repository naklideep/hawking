
import 'package:cloud_firestore/cloud_firestore.dart';

class UserSearchService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<List<Map<String, dynamic>>> searchUsers({
    required String query,
    required String currentUserId,
  }) async {
    final searchText = query.trim().toLowerCase();

    if (searchText.isEmpty) {
      return [];
    }

    try {
      final profiles = _firestore.collection('publicProfiles');

      // Search by display name
      final nameResults = profiles
          .where(
        'displayNameLower',
        isGreaterThanOrEqualTo: searchText,
      )
          .where(
        'displayNameLower',
        isLessThanOrEqualTo: '$searchText\uf8ff',
      )
          .limit(10)
          .get();

      // Search by username
      final usernameResults = profiles
          .where(
        'username',
        isGreaterThanOrEqualTo: searchText,
      )
          .where(
        'username',
        isLessThanOrEqualTo: '$searchText\uf8ff',
      )
          .limit(10)
          .get();

      final snapshots = await Future.wait([
        nameResults,
        usernameResults,
      ]);

      final Map<String, Map<String, dynamic>> uniqueUsers = {};

      for (final snapshot in snapshots) {
        for (final doc in snapshot.docs) {
          if (doc.id == currentUserId) continue;

          uniqueUsers[doc.id] = {
            ...doc.data(),
            'uid': doc.id,
          };
        }
      }

      return uniqueUsers.values.take(10).toList();
    } catch (e) {
      throw Exception('Failed to search users: $e');
    }
  }
}
