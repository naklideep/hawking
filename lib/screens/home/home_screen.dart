import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/channel_provider.dart';
import '../../models/channel_model.dart';
import '../../models/user_model.dart';
import '../../widgets/custom_avatar.dart';
import '../dashboard/dashboard_screen.dart';
import '../profile/profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.userModel;

    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final isPublisher = user.role == 'publisher';

    final pages = [
      _ChannelsTab(user: user),
      if (isPublisher) const DashboardScreen(),
      const ProfileScreen(),
    ];

    return Scaffold(
      body: pages[_currentIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum),
            label: 'Channels',
          ),
          if (isPublisher)
            const NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'Dashboard',
            ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
      floatingActionButton: (_currentIndex == 0 && isPublisher)
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/create-channel'),
              icon: const Icon(Icons.add),
              label: const Text('New Channel'),
            )
          : null,
    );
  }
}

class _ChannelsTab extends StatelessWidget {
  final UserModel user;
  const _ChannelsTab({required this.user});

  @override
  Widget build(BuildContext context) {
    final channelProvider = context.watch<ChannelProvider>();
    final isPublisher = user.role == 'publisher';

    return DefaultTabController(
      length: isPublisher ? 2 : 1,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('PubSub Chat'),
          actions: [
            IconButton(
              icon: const Icon(Icons.search),
              onPressed: () => context.push('/search'),
            ),
          ],
          bottom: isPublisher
              ? const TabBar(
                  tabs: [
                    Tab(text: 'My Channels'),
                    Tab(text: 'Explore Public'),
                  ],
                )
              : null,
        ),
        body: isPublisher
            ? TabBarView(
                children: [
                  _ChannelListStream(
                    stream: channelProvider.getPublisherChannels(user.uid),
                    emptyMessage: "You haven't created any channels yet.\nTap '+ New Channel' to get started.",
                  ),
                  _ChannelListStream(
                    stream: channelProvider.getPublicChannels(),
                    emptyMessage: 'No public channels available.',
                  ),
                ],
              )
            : _ChannelListStream(
                stream: channelProvider.getPublicChannels(),
                emptyMessage: 'No public channels available right now.',
              ),
      ),
    );
  }
}

class _ChannelListStream extends StatelessWidget {
  final Stream<List<ChannelModel>> stream;
  final String emptyMessage;

  const _ChannelListStream({
    required this.stream,
    required this.emptyMessage,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ChannelModel>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }

        final channels = snapshot.data ?? [];
        if (channels.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Text(
                emptyMessage,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: channels.length,
          separatorBuilder: (context, index) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final channel = channels[index];
            return ListTile(
              leading: CustomAvatar(
                name: channel.name,
                imageUrl: channel.imageUrl,
                radius: 24,
              ),
              title: Text(
                channel.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                channel.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.people_outline, size: 14),
                      const SizedBox(width: 4),
                      Text('${channel.memberCount}'),
                    ],
                  ),
                  if (channel.visibility == 'private') ...[
                    const SizedBox(height: 4),
                    const Icon(Icons.lock, size: 14, color: Colors.orange),
                  ],
                ],
              ),
              onTap: () => context.push('/channel/${channel.id}'),
            );
          },
        );
      },
    );
  }
}
