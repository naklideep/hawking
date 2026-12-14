
import 'dart:ui';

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
import '../rides/rides_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().userModel;

    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final isPublisher = user.role == 'publisher';

    final pages = [
      RidesScreen(
        key: ValueKey('rides-${user.uid}'),
        embedded: true,
      ),
      if (isPublisher) const DashboardScreen(),
      const ProfileScreen(),
    ];

    final safeIndex = _currentIndex < pages.length ? _currentIndex : 0;

    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          const _HomeBackground(),
          IndexedStack(
            index: safeIndex,
            children: pages,
          ),
        ],
      ),
      floatingActionButton: safeIndex == 0
          ? FloatingActionButton.extended(
        onPressed: () => context.push('/create-ride'),
        icon: const Icon(Icons.add_road_rounded),
        label: const Text(
          'Create Ride',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      )
          : null,
      bottomNavigationBar: _GlassBottomNavigation(
        selectedIndex: safeIndex,
        isPublisher: isPublisher,
        onSelected: (index) {
          setState(() => _currentIndex = index);
        },
      ),
    );
  }
}

class _HomeBackground extends StatelessWidget {
  const _HomeBackground();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFF8FAFF),
              Color(0xFFF0F4FF),
              Color(0xFFF9FAFD),
            ],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -100,
              right: -80,
              child: _GlowCircle(
                size: 260,
                color: const Color(0xFFB9CCFF),
              ),
            ),
            Positioned(
              top: 300,
              left: -120,
              child: _GlowCircle(
                size: 230,
                color: const Color(0xFFD6C9FF),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlowCircle extends StatelessWidget {
  final double size;
  final Color color;

  const _GlowCircle({
    required this.size,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: 0.25),
        ),
      ),
    );
  }
}

class _GlassBottomNavigation extends StatelessWidget {
  final int selectedIndex;
  final bool isPublisher;
  final ValueChanged<int> onSelected;

  const _GlassBottomNavigation({
    required this.selectedIndex,
    required this.isPublisher,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final items = [
      const _NavItem(
        icon: Icons.directions_car_outlined,
        selectedIcon: Icons.directions_car_rounded,
        label: 'My Rides',
      ),
      if (isPublisher)
        const _NavItem(
          icon: Icons.dashboard_outlined,
          selectedIcon: Icons.dashboard_rounded,
          label: 'Dashboard',
        ),
      const _NavItem(
        icon: Icons.person_outline_rounded,
        selectedIcon: Icons.person_rounded,
        label: 'Profile',
      ),
    ];

    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 9,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(25),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.9),
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF50649A).withValues(alpha: 0.10),
                  blurRadius: 25,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: List.generate(items.length, (index) {
                final item = items[index];
                final selected = selectedIndex == index;

                return Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => onSelected(index),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFFE7EDFF)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            selected ? item.selectedIcon : item.icon,
                            color: selected
                                ? const Color(0xFF5577D9)
                                : const Color(0xFF8993A7),
                            size: 22,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: selected
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: selected
                                  ? const Color(0xFF405FB9)
                                  : const Color(0xFF8993A7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const _NavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}

// Original Channels implementation preserved.
// It is no longer the first HomeScreen tab.

class _ChannelsTab extends StatefulWidget {
  final UserModel user;

  const _ChannelsTab({
    super.key,
    required this.user,
  });

  @override
  State<_ChannelsTab> createState() => _ChannelsTabState();
}

class _ChannelsTabState extends State<_ChannelsTab> {
  late final Stream<List<ChannelModel>> _public;
  Stream<List<ChannelModel>>? _mine;

  @override
  void initState() {
    super.initState();

    final provider = context.read<ChannelProvider>();

    _public = provider.getPublicChannels();

    if (widget.user.role == 'publisher') {
      _mine = provider.getPublisherChannels(widget.user.uid);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPublisher = widget.user.role == 'publisher';

    return DefaultTabController(
      length: isPublisher ? 2 : 1,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          automaticallyImplyLeading: false,
          toolbarHeight: 84,
          titleSpacing: 22,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'PUBSUB',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.2,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Your communities',
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 18),
              child: _GlassIconButton(
                icon: Icons.search_rounded,
                tooltip: 'Search users',
                onTap: () => context.push('/search'),
              ),
            ),
          ],
          bottom: isPublisher
              ? PreferredSize(
            preferredSize: const Size.fromHeight(58),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Container(
                height: 46,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white,
                  ),
                ),
                child: TabBar(
                  indicatorSize: TabBarIndicatorSize.tab,
                  dividerColor: Colors.transparent,
                  indicator: BoxDecoration(
                    color: const Color(0xFFE5ECFF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  labelColor: const Color(0xFF405FB9),
                  unselectedLabelColor: const Color(0xFF8993A7),
                  labelStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                  tabs: const [
                    Tab(text: 'My channels'),
                    Tab(text: 'Explore'),
                  ],
                ),
              ),
            ),
          )
              : null,
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: _RidesShortcut(
                onTap: () => context.push('/rides'),
              ),
            ),
            Expanded(
              child: isPublisher
                  ? TabBarView(
                children: [
                  _ChannelList(
                    stream: _mine!,
                    emptyMessage:
                    "You haven't created a channel yet.\nCreate your first community.",
                    isMine: true,
                  ),
                  _ChannelList(
                    stream: _public,
                    emptyMessage:
                    'No public channels yet. Check back soon.',
                  ),
                ],
              )
                  : _ChannelList(
                stream: _public,
                emptyMessage:
                'No public channels yet. Check back soon.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Material(
          color: Colors.white.withValues(alpha: 0.75),
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Tooltip(
                message: tooltip,
                child: Icon(
                  icon,
                  color: const Color(0xFF405FB9),
                  size: 23,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RidesShortcut extends StatelessWidget {
  final VoidCallback onTap;

  const _RidesShortcut({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(23),
        child: Ink(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFE6EDFF),
                Color(0xFFF2EEFF),
              ],
            ),
            borderRadius: BorderRadius.circular(23),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.95),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF7892D8).withValues(alpha: 0.10),
                blurRadius: 20,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 49,
                height: 49,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.directions_car_rounded,
                  color: Color(0xFF5577D9),
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ride together',
                      style: TextStyle(
                        color: Color(0xFF263B70),
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Create a ride or join with a link',
                      style: TextStyle(
                        color: Color(0xFF7180A4),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: Color(0xFF5577D9),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChannelList extends StatefulWidget {
  final Stream<List<ChannelModel>> stream;
  final String emptyMessage;
  final bool isMine;

  const _ChannelList({
    required this.stream,
    required this.emptyMessage,
    this.isMine = false,
  });

  @override
  State<_ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends State<_ChannelList>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Widget _emptyState(
      BuildContext context, {
        required IconData icon,
        required String title,
        required String message,
      }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: const Color(0xFFE7EDFF),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(
                icon,
                size: 39,
                color: const Color(0xFF5577D9),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              title,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: Color(0xFF26334D),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 9),
            Text(
              message,
              style: const TextStyle(
                color: Color(0xFF8792A7),
                fontSize: 14,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return StreamBuilder<List<ChannelModel>>(
      stream: widget.stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          debugPrint('CHANNEL STREAM ERROR: ${snapshot.error}');
          debugPrint('CHANNEL STACK TRACE: ${snapshot.stackTrace}');

          return _emptyState(
            context,
            icon: Icons.cloud_off_rounded,
            title: 'Something went wrong',
            message:
            "Couldn't load channels. Check your connection and try again.",
          );
        }

        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final channels = snapshot.data!;

        if (channels.isEmpty) {
          return _emptyState(
            context,
            icon: widget.isMine
                ? Icons.add_circle_outline_rounded
                : Icons.forum_outlined,
            title: widget.isMine
                ? 'Your story starts here'
                : 'Find your community',
            message: widget.emptyMessage,
          );
        }

        return ListView.separated(
          key: PageStorageKey(
            widget.isMine ? 'my-channels' : 'public-channels',
          ),
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 120),
          itemCount: channels.length,
          separatorBuilder: (_, __) => const SizedBox(height: 13),
          itemBuilder: (context, index) {
            final channel = channels[index];

            return _ChannelCard(
              channel: channel,
              onTap: () => context.push('/channel/${channel.id}'),
            );
          },
        );
      },
    );
  }
}

class _ChannelCard extends StatelessWidget {
  final ChannelModel channel;
  final VoidCallback onTap;

  const _ChannelCard({
    required this.channel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isPrivate = channel.visibility == 'private';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.95),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF50649A).withValues(alpha: 0.07),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              CustomAvatar(
                name: channel.name,
                imageUrl: channel.imageUrl,
                radius: 27,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            channel.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF26334D),
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (isPrivate)
                          const Padding(
                            padding: EdgeInsets.only(left: 5),
                            child: Icon(
                              Icons.lock_rounded,
                              size: 14,
                              color: Color(0xFF8C91A5),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      channel.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF8792A7),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        const Icon(
                          Icons.people_alt_outlined,
                          size: 14,
                          color: Color(0xFF7188C8),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${channel.memberCount} ${channel.memberCount == 1 ? 'member' : 'members'}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF7188C8),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 9),
                        if (isPrivate)
                          _ChannelTag(
                            label: 'Private',
                            color: const Color(0xFFF0ECFF),
                            textColor: const Color(0xFF7764B2),
                          )
                        else
                          _ChannelTag(
                            label: 'Public',
                            color: const Color(0xFFE8F5F1),
                            textColor: const Color(0xFF3B8E7B),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 15,
                color: Color(0xFF9AA5B9),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChannelTag extends StatelessWidget {
  final String label;
  final Color color;
  final Color textColor;

  const _ChannelTag({
    required this.label,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}
