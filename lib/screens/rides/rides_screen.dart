
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/ride_service.dart';
import 'saved_routes_screen.dart';
import 'notifications_screen.dart';

enum _RideFilter { all, active, ended }

enum _RideMenu { createNew, createFromSaved, manageSaved }

class _C {
  static const bg = Color(0xFFF5F7FF);
  static const primary = Color(0xFF5366D8);
  static const ink = Color(0xFF172044);
  static const muted = Color(0xFF777E9A);
  static const tint = Color(0xFFEEF0FF);
  static const border = Color(0xFFE8EBF5);
  static const green = Color(0xFF159B78);
  static const grey = Color(0xFF8990A5);
  static const amber = Color(0xFFE08A1E);
}

class RidesScreen extends StatefulWidget {
  final String? inviteId;
  final bool embedded;

  const RidesScreen({
    super.key,
    this.inviteId,
    this.embedded = false,
  });

  @override
  State<RidesScreen> createState() => _RidesScreenState();
}

class _RidesScreenState extends State<RidesScreen> {
  final RideService _service = RideService();

  late final String _uid;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _ridesStream;
  _RideFilter _filter = _RideFilter.all;

  static const double _maxContentWidth = 1200;
  static const double _wideBreakpoint = 720;
  static const double _cardMaxWidth = 440;
  static const double _cardBaseHeight = 140;

  @override
  void initState() {
    super.initState();
    _uid = context.read<AuthProvider>().userModel!.uid;
    _loadStream();
  }

  void _loadStream() {
    _ridesStream = _service.rides
        .where('memberIds', arrayContains: _uid)
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  // ───────────────────────── Notifications ─────────────────────────

  Widget _buildNotificationButton() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('notifications')
          .where('read', isEqualTo: false)
          .snapshots(),
      builder: (context, snapshot) {
        final count = snapshot.data?.docs.length ?? 0;

        return IconButton(
          tooltip: 'Notifications',
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => NotificationsScreen(uid: _uid),
              ),
            );
          },
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(
                Icons.notifications_none_rounded,
                size: 25,
                color: _C.ink,
              ),
              if (count > 0)
                Positioned(
                  right: -7,
                  top: -6,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 18,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    decoration: const BoxDecoration(
                      color: Colors.redAccent,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        count > 99 ? '99+' : '$count',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  // ───────────────────────── Menu actions ─────────────────────────

  void _onMenuSelected(_RideMenu item) {
    switch (item) {
      case _RideMenu.createNew:
        context.push('/create-ride');
        break;
      case _RideMenu.createFromSaved:
        _pickSavedRoute();
        break;
      case _RideMenu.manageSaved:
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const SavedRoutesScreen(),
          ),
        );
        break;
    }
  }

  void _createFromSavedRoute(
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

  Future<void> _pickSavedRoute() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        final maxHeight =
            MediaQuery.of(sheetContext).size.height * 0.7;

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  'Create ride from a saved route',
                  style: TextStyle(
                    color: _C.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  'Pick a route. You can still change it before creating.',
                  style: TextStyle(
                    color: Colors.blueGrey.shade500,
                    fontSize: 12.5,
                  ),
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _service.watchSavedRoutes(_uid),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Padding(
                        padding: EdgeInsets.all(28),
                        child: Center(
                          child: Text('Could not load saved routes.'),
                        ),
                      );
                    }

                    if (!snapshot.hasData) {
                      return const Padding(
                        padding: EdgeInsets.all(28),
                        child: Center(
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }

                    final routes = snapshot.data!.docs;

                    if (routes.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.bookmark_border_rounded,
                              size: 44,
                              color: Colors.grey.shade400,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'No saved routes yet',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: _C.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Save a route while creating a ride and it '
                                  'will show up here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.blueGrey.shade500,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(sheetContext);
                                if (mounted) {
                                  context.push('/create-ride');
                                }
                              },
                              icon: const Icon(Icons.add_road),
                              label: const Text('Create new ride'),
                              style: FilledButton.styleFrom(
                                backgroundColor: _C.primary,
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    return ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                      itemCount: routes.length,
                      separatorBuilder: (_, __) =>
                      const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final doc = routes[index];
                        final data = doc.data();
                        final name =
                            data['name']?.toString() ?? 'Unnamed route';

                        return Material(
                          color: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: const BorderSide(color: _C.border),
                          ),
                          child: ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: _C.tint,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: const Icon(
                                Icons.bookmark_rounded,
                                color: _C.primary,
                              ),
                            ),
                            title: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: _C.ink,
                              ),
                            ),
                            subtitle: const Text('Tap to create a ride'),
                            trailing: const Icon(
                              Icons.chevron_right_rounded,
                              color: _C.primary,
                            ),
                            onTap: () {
                              Navigator.pop(sheetContext);
                              if (!mounted) return;
                              _createFromSavedRoute(doc.id, data);
                            },
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ───────────────────────── Build ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final content = _buildContent();

    if (widget.embedded) return content;

    return Scaffold(
      backgroundColor: _C.bg,
      appBar: AppBar(
        title: const Text('My Rides'),
        backgroundColor: _C.bg,
        surfaceTintColor: Colors.transparent,
        actions: [
          _buildNotificationButton(),
          const SizedBox(width: 8),
        ],
      ),
      body: content,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/create-ride'),
        backgroundColor: _C.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_road),
        label: const Text('Create Ride'),
      ),
    );
  }

  Widget _buildContent() {
    return SafeArea(
      bottom: false,
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _ridesStream,
        builder: (context, snapshot) {
          final docs = snapshot.data?.docs ?? [];
          final activeCount =
              docs.where((d) => d.data()['active'] == true).length;
          final endedCount = docs.length - activeCount;

          return LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final wide = w >= _wideBreakpoint;

              final basePad = wide ? 24.0 : 16.0;
              final side = math.max(
                basePad,
                (w - _maxContentWidth) / 2,
              );

              Widget boxed(Widget child) => SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: child,
                ),
              );

              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (widget.embedded) boxed(_buildHeader(wide)),
                  boxed(_buildActions(wide)),
                  if (docs.isNotEmpty)
                    boxed(
                      _buildFilterChips(
                        docs.length,
                        activeCount,
                        endedCount,
                      ),
                    ),
                  ..._buildBodySlivers(snapshot, docs, side),
                ],
              );
            },
          );
        },
      ),
    );
  }

  List<Widget> _buildBodySlivers(
      AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot,
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      double side,
      ) {
    Widget fill(Widget child) => SliverFillRemaining(
      hasScrollBody: false,
      child: child,
    );

    if (snapshot.hasError) {
      return [fill(_buildErrorState())];
    }

    if (snapshot.connectionState == ConnectionState.waiting &&
        docs.isEmpty) {
      return [_gridSliver(side, 6, (_, __) => _skeletonCard())];
    }

    if (docs.isEmpty) {
      return [fill(_buildEmptyState())];
    }

    final filtered = docs.where((d) {
      final active = d.data()['active'] == true;

      switch (_filter) {
        case _RideFilter.all:
          return true;
        case _RideFilter.active:
          return active;
        case _RideFilter.ended:
          return !active;
      }
    }).toList()
      ..sort((a, b) {
        final aa = a.data()['active'] == true ? 0 : 1;
        final bb = b.data()['active'] == true ? 0 : 1;
        return aa.compareTo(bb);
      });

    if (filtered.isEmpty) {
      return [fill(_buildFilterEmpty())];
    }

    return [
      _gridSliver(side, filtered.length, (context, index) {
        final doc = filtered[index];
        final data = doc.data();

        return _buildRideCard(
          rideId: doc.id,
          title: (data['title'] ?? 'Untitled ride').toString(),
          isDriver: data['driverId'] == _uid,
          isActive: data['active'] == true,
          members: (data['memberIds'] as List?)?.length ?? 0,
          maxMembers:
          (data['maxMembers'] as num?)?.toInt() ?? defaultMaxMembers,
        );
      }),
    ];
  }

  Widget _gridSliver(
      double side,
      int count,
      Widget Function(BuildContext, int) builder,
      ) {
    final scale =
        MediaQuery.textScalerOf(context).scale(14).clamp(14.0, 22.0) /
            14;

    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        side,
        4,
        side,
        widget.embedded ? 24 : 96,
      ),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: _cardMaxWidth,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: _cardBaseHeight * scale,
        ),
        delegate: SliverChildBuilderDelegate(
          builder,
          childCount: count,
        ),
      ),
    );
  }

  // ───────────────────────── Header & actions ─────────────────────────

  Widget _buildHeader(bool wide) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'YOUR JOURNEYS',
            style: TextStyle(
              color: _C.muted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'My Rides',
            style: TextStyle(
              color: _C.ink,
              fontSize: wide ? 36 : 29,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Manage your rides and travel together.',
            style: TextStyle(
              color: Colors.blueGrey.shade500,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOptionsMenu() {
    PopupMenuItem<_RideMenu> item(
        _RideMenu value,
        IconData icon,
        String label,
        ) {
      return PopupMenuItem<_RideMenu>(
        value: value,
        child: Row(
          children: [
            Icon(icon, size: 20, color: _C.primary),
            const SizedBox(width: 12),
            Flexible(child: Text(label)),
          ],
        ),
      );
    }

    return PopupMenuButton<_RideMenu>(
      tooltip: 'Create ride & saved routes',
      onSelected: _onMenuSelected,
      offset: const Offset(0, 52),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      itemBuilder: (context) => [
        item(_RideMenu.createNew, Icons.add_road, 'Create new ride'),
        item(
          _RideMenu.createFromSaved,
          Icons.bookmark_added_outlined,
          'Create from saved route',
        ),
        const PopupMenuDivider(),
        item(
          _RideMenu.manageSaved,
          Icons.bookmarks_outlined,
          'Manage saved routes',
        ),
      ],
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _C.primary, width: 1.2),
        ),
        child: const Icon(
          Icons.more_vert_rounded,
          color: _C.primary,
        ),
      ),
    );
  }

  Widget _buildActions(bool wide) {
    final findButton = FilledButton.icon(
      onPressed: () => context.push('/find-rides'),
      icon: const Icon(Icons.search_rounded),
      label: const Text(
        'Find a Ride',
        overflow: TextOverflow.ellipsis,
      ),
      style: FilledButton.styleFrom(
        backgroundColor: _C.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        0,
        widget.embedded ? 14 : 12,
        0,
        8,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wide ? 420 : double.infinity,
          ),
          child: Row(
            children: [
              Expanded(child: findButton),
              const SizedBox(width: 6),
              _buildNotificationButton(),
              const SizedBox(width: 4),
              _buildOptionsMenu(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChips(int all, int active, int ended) {
    Widget chip(_RideFilter value, String label, int count) {
      final selected = _filter == value;

      return ChoiceChip(
        label: Text('$label · $count'),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => _filter = value),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : _C.muted,
        ),
        backgroundColor: Colors.white,
        selectedColor: _C.primary,
        side: BorderSide(
          color: selected ? _C.primary : _C.border,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(30),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          chip(_RideFilter.all, 'All', all),
          chip(_RideFilter.active, 'Active', active),
          chip(_RideFilter.ended, 'Ended', ended),
        ],
      ),
    );
  }

  // ───────────────────────── Ride card ─────────────────────────

  Widget _buildRideCard({
    required String rideId,
    required String title,
    required bool isDriver,
    required bool isActive,
    required int members,
    required int maxMembers,
  }) {
    final statusColor = isActive ? _C.green : _C.grey;
    final isFull = maxMembers > 0 && members >= maxMembers;

    final progress = maxMembers > 0
        ? (members / maxMembers).clamp(0.0, 1.0)
        : 0.0;

    final role = isDriver ? 'Driver' : 'Passenger';

    return Semantics(
      button: true,
      label: '$title, $role, $members of $maxMembers members, '
          '${isActive ? 'active' : 'ended'}',
      child: Material(
        color: Colors.white,
        elevation: 0,
        shadowColor: const Color(0xFF25376D).withOpacity(0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _C.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => context.push('/ride/$rideId'),
          child: Opacity(
            opacity: isActive ? 1 : 0.78,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: _C.tint,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          isDriver
                              ? Icons.drive_eta_rounded
                              : Icons.person_rounded,
                          color: _C.primary,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _C.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isDriver
                                  ? 'You are the driver'
                                  : 'You are a passenger',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.blueGrey.shade500,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _pill(
                        text: isActive ? 'Active' : 'Ended',
                        color: statusColor,
                        dot: true,
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          backgroundColor: _C.tint,
                          valueColor: AlwaysStoppedAnimation(
                            isFull ? _C.amber : _C.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(
                            Icons.people_alt_outlined,
                            size: 17,
                            color: Colors.blueGrey.shade400,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '$members / $maxMembers members',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.blueGrey.shade600,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (isFull && isActive) ...[
                            const SizedBox(width: 8),
                            _pill(
                              text: 'Full',
                              color: _C.amber,
                            ),
                          ],
                          const Spacer(),
                          Text(
                            'Open',
                            style: TextStyle(
                              color: _C.primary.withOpacity(0.9),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: _C.primary,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill({
    required String text,
    required Color color,
    bool dot = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── States ─────────────────────────

  Widget _skeletonCard() {
    Widget bar(double? w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: const Color(0xFFE6E9F5),
        borderRadius: BorderRadius.circular(8),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _C.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFFE6E9F5),
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FractionallySizedBox(
                      widthFactor: 0.6,
                      child: bar(null, 14),
                    ),
                    const SizedBox(height: 8),
                    FractionallySizedBox(
                      widthFactor: 0.4,
                      child: bar(null, 10),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bar(double.infinity, 6),
              const SizedBox(height: 12),
              bar(110, 10),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return _stateView(
      icon: Icons.cloud_off_rounded,
      title: 'Couldn’t load your rides',
      message: 'Check your connection and try again.',
      actions: [
        FilledButton.icon(
          onPressed: () => setState(_loadStream),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
          style: FilledButton.styleFrom(
            backgroundColor: _C.primary,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return _stateView(
      icon: Icons.directions_car_outlined,
      title: 'No rides yet',
      message: 'Create a ride, or find one and send a request to the driver.',
      actions: [
        FilledButton.icon(
          onPressed: () => context.push('/find-rides'),
          icon: const Icon(Icons.search_rounded),
          label: const Text('Find a Ride'),
          style: FilledButton.styleFrom(
            backgroundColor: _C.primary,
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => context.push('/create-ride'),
          icon: const Icon(Icons.add_road),
          label: const Text('Create'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _C.primary,
          ),
        ),
      ],
    );
  }

  Widget _buildFilterEmpty() {
    final label =
    _filter == _RideFilter.active ? 'active' : 'ended';

    return _stateView(
      icon: Icons.filter_list_off_rounded,
      title: 'No $label rides',
      message: 'Try a different filter to see your other rides.',
      actions: [
        TextButton(
          onPressed: () {
            setState(() => _filter = _RideFilter.all);
          },
          child: const Text('Show all rides'),
        ),
      ],
    );
  }

  Widget _stateView({
    required IconData icon,
    required String title,
    required String message,
    List<Widget> actions = const [],
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 86,
                height: 86,
                decoration: BoxDecoration(
                  color: _C.tint,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Icon(
                  icon,
                  size: 42,
                  color: const Color(0xFF5968D9),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _C.ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.blueGrey.shade500,
                  fontSize: 13,
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
