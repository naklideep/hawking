import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/channel_provider.dart';
import '../../models/group_model.dart';
import '../../widgets/custom_avatar.dart';

class ChannelGroupsScreen extends StatelessWidget {
  final String channelId;

  const ChannelGroupsScreen({super.key, required this.channelId});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final channelProvider = context.watch<ChannelProvider>();
    final user = auth.userModel;

    return StreamBuilder(
      stream: channelProvider.getChannel(channelId),
      builder: (context, channelSnap) {
        final channel = channelSnap.data;
        final isOwner = channel?.ownerId == user?.uid;

        return Scaffold(
          appBar: AppBar(
            title: Text(channel != null ? '${channel.name} - Groups' : 'Channel Groups'),
            actions: [
              if (isOwner)
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Create Group',
                  onPressed: () => context.push('/channel/$channelId/create-group'),
                ),
            ],
          ),
          body: StreamBuilder<List<GroupModel>>(
            stream: channelProvider.getChannelGroups(channelId),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              final groups = snapshot.data ?? [];
              if (groups.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.groups_outlined, size: 64, color: Colors.grey),
                      const SizedBox(height: 16),
                      const Text('No groups in this channel yet.'),
                      if (isOwner) ...[
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: () => context.push('/channel/$channelId/create-group'),
                          icon: const Icon(Icons.add),
                          label: const Text('Create First Group'),
                        ),
                      ],
                    ],
                  ),
                );
              }

              return ListView.separated(
                itemCount: groups.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final group = groups[index];
                  return ListTile(
                    leading: CustomAvatar(
                      name: group.name,
                      imageUrl: group.imageUrl,
                      radius: 22,
                    ),
                    title: Text(
                      group.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      group.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.people_outline, size: 14),
                        const SizedBox(width: 4),
                        Text('${group.memberCount}'),
                        const SizedBox(width: 8),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () => context.push('/group/${group.id}'),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}
