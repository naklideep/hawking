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
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream;

  @override
  void initState() {
    super.initState();
    final uid = context.read<AuthProvider>().userModel!.uid;
    _stream = RideService().watchSavedRoutes(uid);
  }

  void _use(String id, Map<String, dynamic> data) {
    context.push('/create-ride', extra: {
      'savedRouteId': id,
      'name': data['name']?.toString() ?? 'My saved route',
      'start': data['start'],
      'end': data['end'],
      'pickup': data['pickup'],
      'mode': 'reuse',
    });
  }

  Future<void> _delete(DocumentReference ref, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete route?'),
        content: Text('"$name" will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await ref.delete();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete the route.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Saved routes')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Could not load saved routes.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final routes = snapshot.data!.docs;
          if (routes.isEmpty) {
            return const Center(child: Text('No saved routes yet.'));
          }

          return ListView.builder(
            padding: EdgeInsets.fromLTRB(
              12,
              12,
              12,
              12 + MediaQuery.paddingOf(context).bottom,
            ),
            itemCount: routes.length,
            itemBuilder: (context, i) {
              final doc = routes[i];
              final data = doc.data();
              final name = data['name']?.toString() ?? 'Unnamed route';

              return Card(
                child: ListTile(
                  leading: const Icon(Icons.bookmark_rounded),
                  title: Text(name),
                  subtitle: const Text('Tap to create a ride'),
                  onTap: () => _use(doc.id, data),
                  trailing: IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(doc.reference, name),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}