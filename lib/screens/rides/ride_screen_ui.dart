part of 'ride_screen.dart';

// All UI pieces of RideScreen. Same library as ride_screen.dart, so these
// methods can read the private state fields directly.
extension _RideScreenUi on _RideScreenState {
  // ---------------------------------------------------------------------------
  // UI HELPERS
  // ---------------------------------------------------------------------------

  String _timeLabel(dynamic timestamp) {
    if (timestamp is! Timestamp) return '';

    final date = timestamp.toDate();
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }

  bool _isLive(String uid) {
    if (uid == _user.uid) return _myLocation != null;

    final location = _others[uid];
    final geo = location?['point'];
    final ts = location?['updatedAt'];

    return geo is GeoPoint &&
        ts is Timestamp &&
        DateTime.now().difference(ts.toDate()).inSeconds < 60;
  }

  Widget _appBarSpinner() {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    );
  }

  Widget _mapButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surface,
      elevation: 3,
      shadowColor: Colors.black45,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        constraints: const BoxConstraints.tightFor(width: 42, height: 42),
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: 21, color: scheme.onSurface),
      ),
    );
  }

  Widget _statusPill({
    required bool active,
    required bool sharing,
    required bool completed,
  }) {
    final scheme = Theme.of(context).colorScheme;

    final Color dot;
    final String label;

    if (!active && completed) {
      dot = Colors.green;
      label = 'Ride completed';
    } else if (!active) {
      dot = Colors.grey;
      label = 'Ride ended';
    } else if (sharing) {
      dot = Colors.green;
      label = 'Sharing live location';
    } else {
      dot = Colors.orange;
      label = 'Getting your location...';
    }

    return Material(
      color: scheme.surface.withValues(alpha: 0.95),
      elevation: 3,
      shadowColor: Colors.black45,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: dot),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _roleChip(bool driver) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: driver
            ? Colors.deepPurple.withValues(alpha: 0.12)
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            driver ? Icons.directions_car_rounded : Icons.person_rounded,
            size: 13,
            color: driver ? Colors.deepPurple : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(
            driver ? 'Driver' : 'Passenger',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: driver ? Colors.deepPurple : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _attendanceChip({
    required bool known,
    required bool present,
    VoidCallback? onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;

    final color = !known
        ? scheme.outline
        : present
        ? Colors.green
        : Colors.red;

    final label = !known
        ? 'Unknown'
        : present
        ? 'Present'
        : 'Absent';

    final icon = !known
        ? Icons.help_outline
        : present
        ? Icons.check_circle
        : Icons.cancel;

    return Material(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 2),
                Icon(Icons.swap_horiz_rounded, size: 14, color: color),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // NOTIFICATION BELL
  Widget _notificationBell() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _notificationsStream,
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];
        final unread = docs.where((d) => d.data()['read'] != true).length;

        return IconButton(
          tooltip: 'Notifications',
          onPressed: _showNotifications,
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: const Icon(Icons.notifications_rounded),
          ),
        );
      },
    );
  }

  void _showNotifications() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) {
        final maxHeight = MediaQuery.of(context).size.height * 0.65;

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _notificationsStream,
            builder: (context, snapshot) {
              final docs = (snapshot.data?.docs ?? []).toList()
                ..sort((a, b) {
                  final at = (a.data()['createdAt'] as Timestamp?)
                      ?.millisecondsSinceEpoch ??
                      0;
                  final bt = (b.data()['createdAt'] as Timestamp?)
                      ?.millisecondsSinceEpoch ??
                      0;
                  return bt.compareTo(at);
                });

              if (docs.isEmpty) {
                return SizedBox(
                  height: 180,
                  child: _centeredMessage(
                    Icons.notifications_none_rounded,
                    'No notifications yet.',
                  ),
                );
              }

              return ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                itemCount: docs.length,
                itemBuilder: (context, i) {
                  final n = docs[i].data();
                  final unread = n['read'] != true;

                  return ListTile(
                    leading: Icon(
                      switch (n['type']) {
                        'pickup_nearby' => Icons.directions_car_rounded,
                        'request_approved' => Icons.how_to_reg_rounded,
                        _ => Icons.alt_route_rounded,
                      },
                      color: unread ? Colors.teal : null,
                    ),
                    title: Text(
                      n['message']?.toString() ?? 'Notification',
                      style: TextStyle(
                        fontWeight:
                        unread ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    trailing: Text(
                      _timeLabel(n['createdAt']),
                      style: const TextStyle(fontSize: 11),
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    ).whenComplete(() {
      RideService()
          .markNotificationsRead(widget.rideId, _user.uid)
          .catchError((_) {});
    });
  }

  // PENDING RIDE REQUESTS BANNER (driver only)
  Widget _requestsPanel() {
    final scheme = Theme.of(context).colorScheme;

    return StreamBuilder<List<JoinRequestModel>>(
      stream: _requestsStream,
      builder: (context, snapshot) {
        final requests = snapshot.data ?? [];
        if (requests.isEmpty) return const SizedBox.shrink();

        // Grows with the number of requests, capped so it never swallows
        // the panel on small screens.
        final height = math.min(168.0, 46.0 + 56.0 * requests.length);

        return Container(
          width: double.infinity,
          height: height,
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
          color: scheme.tertiaryContainer.withValues(alpha: 0.6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Badge(
                    label: Text('${requests.length}'),
                    child: const Icon(Icons.how_to_reg_rounded, size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Pending ride requests',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: requests.length,
                  itemBuilder: (context, i) {
                    final r = requests[i];
                    final hasPhoto = r.userPhotoUrl?.isNotEmpty ?? false;

                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundImage:
                        hasPhoto ? NetworkImage(r.userPhotoUrl!) : null,
                        child: hasPhoto
                            ? null
                            : const Icon(Icons.person, size: 18),
                      ),
                      title: Text(
                        r.userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: r.message == null
                          ? null
                          : Text(
                        r.message!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Decline',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _rejectRequest(r),
                            icon: Icon(
                              Icons.close_rounded,
                              color: scheme.error,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Approve',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _approveRequest(r),
                            icon: const Icon(
                              Icons.check_circle_rounded,
                              color: Colors.green,
                            ),
                          ),
                        ],
                      ),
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

  // MEMBER TILE
  Widget _memberTile(String uid, String driverId, bool active) {
    final isMe = uid == _user.uid;
    final isDriverTile = uid == driverId;

    final location = isMe ? null : _others[uid];
    final lastSeen = _timeLabel(location?['updatedAt']);
    final isLive = _isLive(uid);

    return _LiveDoc(
      ref: _attendanceRef(uid),
      builder: (context, attendanceSnapshot) {
        final attendanceStatus =
        attendanceSnapshot.data?.data()?['status']?.toString();

        final attendanceKnown = !attendanceSnapshot.hasError &&
            attendanceSnapshot.hasData &&
            attendanceSnapshot.data!.exists &&
            (attendanceStatus == 'present' || attendanceStatus == 'absent');

        final isPresent = attendanceStatus == 'present';

        return _LiveDoc(
          ref: _profileRef(uid),
          builder: (context, snapshot) {
            final scheme = Theme.of(context).colorScheme;
            final profile = snapshot.data?.data();

            final name = profile?['displayName']?.toString() ??
                (isMe ? _user.displayName : 'Member');
            final username = profile?['username']?.toString() ?? '';
            final photoURL = profile?['photoURL']?.toString();
            final hasPhoto = photoURL != null && photoURL.isNotEmpty;

            final statusText = isLive
                ? 'Live now'
                : lastSeen.isNotEmpty
                ? 'Last seen $lastSeen'
                : 'Location off';

            // Passengers can flip their own attendance right from the list.
            final canToggleOwn = isMe && !isDriverTile && active;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: isMe
                    ? scheme.primaryContainer.withValues(alpha: 0.45)
                    : scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  // Tapping the tile opens the profile; only the attendance
                  // chip changes attendance, so it can't happen by accident.
                  onTap: () {
                    _focusMember(uid);
                    _showMemberDetails(uid);
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    child: Row(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundImage:
                              hasPhoto ? NetworkImage(photoURL) : null,
                              child:
                              hasPhoto ? null : const Icon(Icons.person),
                            ),
                            Positioned(
                              right: -1,
                              bottom: -1,
                              child: Container(
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                  color: isLive ? Colors.green : Colors.grey,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: scheme.surface,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Wrap so the role chip drops under the name on
                              // narrow screens instead of overflowing.
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    isMe ? '$name (You)' : name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  _roleChip(isDriverTile),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                username.isNotEmpty
                                    ? '@$username  \u2022  $statusText'
                                    : statusText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isLive
                                      ? Colors.green.shade700
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 6),
                              _attendanceChip(
                                known: attendanceKnown,
                                present: isPresent,
                                // Works even before an attendance doc exists,
                                // so a passenger can mark themselves present.
                                onTap: canToggleOwn &&
                                    !attendanceSnapshot.hasError &&
                                    !_updatingAttendance
                                    ? () => _setMyAttendance(
                                  isPresent ? 'absent' : 'present',
                                )
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        if (_isDriver && !isDriverTile && active)
                          IconButton(
                            tooltip: 'Remove passenger',
                            onPressed: () => _removeMember(uid, name),
                            icon: Icon(
                              Icons.person_remove_alt_1,
                              size: 20,
                              color: scheme.error,
                            ),
                          )
                        else
                          Icon(
                            Icons.chevron_right_rounded,
                            color: scheme.outline,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showMemberDetails(String uid) {
    final isDriverMember = uid == _data?['driverId'];
    final isMe = uid == _user.uid;

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        // Own listener for this sheet (see _LiveDoc).
        return _LiveDoc(
          ref: _profileRef(uid),
          builder: (context, snapshot) {
            // Firestore returned an error (usually security rules).
            if (snapshot.hasError) {
              return const Padding(
                padding: EdgeInsets.all(30),
                child: Center(
                  child: Text(
                    'Could not load profile. Please try again.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            // Still waiting for the first Firestore response.
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const SizedBox(
                height: 180,
                child: Center(child: CircularProgressIndicator()),
              );
            }

            // Loaded, but this member has no public profile document.
            if (!snapshot.hasData || !snapshot.data!.exists) {
              return const Padding(
                padding: EdgeInsets.all(30),
                child: Center(
                  child: Text(
                    'Profile information is unavailable.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            final profile = snapshot.data!.data() ?? {};

            final name = profile['displayName']?.toString() ??
                (isMe ? _user.displayName : 'Member');

            final username = profile['username']?.toString() ?? '';
            final photo = profile['photoURL']?.toString();

            final location = isMe ? null : _others[uid];
            final timestamp = location?['updatedAt'];
            final isLive = _isLive(uid);

            final active = _data?['active'] == true;
            final isCurrentMember = _memberIds.contains(_user.uid);

            // Scrollable so it never overflows in landscape or split-screen.
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 40,
                    backgroundImage: photo != null && photo.isNotEmpty
                        ? NetworkImage(photo)
                        : null,
                    child: photo == null || photo.isEmpty
                        ? const Icon(Icons.person, size: 40)
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (username.isNotEmpty) Text('@$username'),
                  const SizedBox(height: 12),
                  _roleChip(isDriverMember),
                  const SizedBox(height: 12),
                  _LiveDoc(
                    ref: _attendanceRef(uid),
                    builder: (context, attendanceSnapshot) {
                      final status = attendanceSnapshot.data
                          ?.data()?['status']
                          ?.toString();

                      final known = !attendanceSnapshot.hasError &&
                          attendanceSnapshot.hasData &&
                          attendanceSnapshot.data!.exists &&
                          (status == 'present' || status == 'absent');

                      final isPresent = status == 'present';

                      final attendanceColor = !known
                          ? Theme.of(context).colorScheme.outline
                          : isPresent
                          ? Colors.green
                          : Colors.red;

                      return Column(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              !known
                                  ? Icons.help_outline
                                  : isPresent
                                  ? Icons.check_circle
                                  : Icons.cancel,
                              color: attendanceColor,
                            ),
                            title: const Text('Attendance'),
                            subtitle: Text(
                              attendanceSnapshot.hasError
                                  ? 'Unable to load attendance'
                                  : !known
                                  ? 'Not recorded yet'
                                  : isPresent
                                  ? 'Present'
                                  : 'Absent',
                              style: TextStyle(
                                color: attendanceColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (isMe &&
                              !isDriverMember &&
                              active &&
                              isCurrentMember)
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                  isPresent ? Colors.red : Colors.green,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _updatingAttendance ||
                                    attendanceSnapshot.hasError
                                    ? null
                                    : () => _setMyAttendance(
                                  isPresent ? 'absent' : 'present',
                                ),
                                icon: Icon(
                                  isPresent
                                      ? Icons.event_busy
                                      : Icons.event_available,
                                ),
                                label: Text(
                                  isPresent
                                      ? 'Mark Myself Absent'
                                      : 'Mark Myself Present',
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.circle,
                      size: 13,
                      color: isLive ? Colors.green : Colors.grey,
                    ),
                    title: const Text('Location status'),
                    subtitle: Text(
                      isLive
                          ? 'Sharing live location'
                          : 'Offline / Location unavailable',
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.access_time),
                    title: const Text('Last location update'),
                    subtitle: Text(
                      _timeLabel(timestamp).isEmpty
                          ? 'No recent location update'
                          : _timeLabel(timestamp),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Marker _marker(
      LatLng point,
      IconData icon,
      Color color,
      String label, {
        VoidCallback? onTap,
      }) {
    return Marker(
      point: point,
      width: 110,
      height: 70,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(icon, color: Colors.white, size: 18),
            ),
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 7,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.black,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // CHAT BUBBLE - [showName] is true for the first bubble of a sender's run.
  Widget _chatBubble(Map<String, dynamic> message, {required bool showName}) {
    final scheme = Theme.of(context).colorScheme;
    final isMe = message['senderId'] == _user.uid;
    final time = _timeLabel(message['sentAt']);

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(_panelWidth * 0.80, 460),
        ),
        child: Container(
          margin: EdgeInsets.fromLTRB(12, showName || isMe ? 6 : 2, 12, 2),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: isMe
                ? scheme.primaryContainer
                : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isMe ? 16 : 4),
              bottomRight: Radius.circular(isMe ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isMe && showName)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    message['name']?.toString() ?? 'Member',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: scheme.primary,
                    ),
                  ),
                ),
              Text(
                message['text']?.toString() ?? '',
                style: const TextStyle(fontSize: 14.5),
              ),
              if (time.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      time,
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _centeredMessage(IconData icon, String text) {
    final scheme = Theme.of(context).colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: scheme.outline),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB CONTENT
  // ---------------------------------------------------------------------------

  Widget _membersTab(List<String> members, String driverId, bool active) {
    // Driver first, then you, then everyone else.
    final sorted = [...members]..sort((a, b) {
      int rank(String id) => id == driverId
          ? 0
          : id == _user.uid
          ? 1
          : 2;
      return rank(a).compareTo(rank(b));
    });

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
      itemCount: sorted.length,
      itemBuilder: (context, index) =>
          _memberTile(sorted[index], driverId, active),
    );
  }

  Widget _chatTab({required bool active, required bool isMember}) {
    final scheme = Theme.of(context).colorScheme;
    final canChat = active && isMember;

    return LayoutBuilder(
      builder: (context, box) {
        // Hide quick replies when vertical space is tight (landscape + keyboard).
        final showQuickReplies = box.maxHeight >= 260;

        return Column(
          children: [
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _messagesStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError && !snapshot.hasData) {
                    return _centeredMessage(
                      Icons.cloud_off_outlined,
                      'Unable to load chat.',
                    );
                  }

                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final messages = snapshot.data?.docs ?? [];

                  if (messages.isEmpty) {
                    return _centeredMessage(
                      Icons.waving_hand_outlined,
                      'No messages yet. Say hello!',
                    );
                  }

                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final doc = messages[index];
                      final data = doc.data();

                      // List is newest-first, so index + 1 is the previous message.
                      final olderSender = index + 1 < messages.length
                          ? messages[index + 1].data()['senderId']
                          : null;

                      return KeyedSubtree(
                        key: ValueKey(doc.id),
                        child: _chatBubble(
                          data,
                          showName: olderSender != data['senderId'],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            if (canChat) ...[
              if (showQuickReplies)
                SizedBox(
                  height: 42,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _quickReplies.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) => ActionChip(
                      label: Text(
                        _quickReplies[i],
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: _sending
                          ? null
                          : () => _sendQuickReply(_quickReplies[i]),
                    ),
                  ),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _messageController,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.send,
                          minLines: 1,
                          maxLines: 3,
                          onSubmitted: (_) => _sendMessage(),
                          decoration: InputDecoration(
                            hintText: 'Write a message...',
                            filled: true,
                            fillColor: scheme.surfaceContainerHighest,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(26),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        tooltip: 'Send',
                        onPressed: _sending ? null : _sendMessage,
                        icon: _sending
                            ? const SizedBox(
                          width: 18,
                          height: 18,
                          child:
                          CircularProgressIndicator(strokeWidth: 2),
                        )
                            : const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ] else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 16,
                ),
                color: scheme.surfaceContainerLow,
                child: SafeArea(
                  top: false,
                  child: Text(
                    active
                        ? 'Only ride members can send messages.'
                        : 'Chat is closed because this ride has ended.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // RESPONSIVE LAYOUT PIECES
  // ---------------------------------------------------------------------------

  // The map with its overlays (status pill + control buttons).
  Widget _mapView({
    required List<LatLng> route,
    required LatLng? endPoint,
    required LatLng? pickupPoint,
    required List<Marker> markers,
    required bool active,
    required bool isCompleted,
  }) {
    const fallback = LatLng(21.1702, 72.8311);

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCameraFit: route.length >= 2
                ? CameraFit.coordinates(
              coordinates: route,
              padding: const EdgeInsets.all(40),
            )
                : CameraFit.bounds(
              bounds: LatLngBounds(
                endPoint ?? fallback,
                endPoint ?? fallback,
              ),
              padding: const EdgeInsets.all(40),
            ),
            initialCenter: fallback,
            initialZoom: 12,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.pubsub.pubsub_chat',
            ),
            if (route.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: route,
                    strokeWidth: 5,
                    color: Colors.indigo,
                    borderStrokeWidth: 2,
                    borderColor: Colors.white,
                  ),
                ],
              ),
            MarkerLayer(markers: markers),
            const SimpleAttributionWidget(
              source: Text('OpenStreetMap contributors'),
            ),
          ],
        ),

        // Status pill - leaves room on the right for the control buttons.
        Positioned(
          top: 10,
          left: 10,
          right: 64,
          child: Align(
            alignment: Alignment.topLeft,
            child: _statusPill(
              active: active,
              sharing: _myLocation != null,
              completed: isCompleted,
            ),
          ),
        ),

        // Map controls. A vertical Wrap flows into a second column when the
        // map is too short to fit them all, so nothing ever overflows.
        Positioned(
          top: 10,
          right: 10,
          bottom: 28,
          child: Wrap(
            direction: Axis.vertical,
            textDirection: TextDirection.rtl,
            spacing: 8,
            runSpacing: 8,
            children: [
              _mapButton(
                icon: Icons.fit_screen_rounded,
                tooltip: 'Show full route',
                onPressed: () => _fitRoute(route, endPoint),
              ),
              _mapButton(
                icon: Icons.my_location,
                tooltip: 'Go to my location',
                onPressed: () => _focusMember(_user.uid),
              ),
              if (pickupPoint != null)
                _mapButton(
                  icon: Icons.place_rounded,
                  tooltip: 'Go to pickup point',
                  onPressed: () => _focusPoint(pickupPoint),
                ),
              if (endPoint != null)
                _mapButton(
                  icon: Icons.flag_rounded,
                  tooltip: 'Go to destination',
                  onPressed: () => _focusPoint(endPoint),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // Requests (driver) + Members / Chat tabs.
  Widget _panel({
    required List<String> members,
    required String driverId,
    required bool active,
    required bool isMember,
    required int maxMembers,
    required bool keyboardOpen,
    required bool wide,
  }) {
    final scheme = Theme.of(context).colorScheme;

    final shape = wide
        ? RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: BorderSide(color: scheme.outlineVariant),
    )
        : const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    );

    return Material(
      color: scheme.surface,
      elevation: wide ? 0 : 6,
      shadowColor: Colors.black54,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (active && _isDriver && !keyboardOpen) _requestsPanel(),
          TabBar(
            controller: _tabs,
            dividerColor: scheme.outlineVariant,
            labelPadding: EdgeInsets.zero,
            tabs: [
              Tab(
                height: 46,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.groups_rounded, size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Members (${members.length}/$maxMembers)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Tab(
                height: 46,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Badge(
                      isLabelVisible: _unreadChat > 0,
                      label: Text(_unreadChat > 9 ? '9+' : '$_unreadChat'),
                      child: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text('Chat'),
                  ],
                ),
              ),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _membersTab(members, driverId, active),
                _chatTab(active: active, isMember: isMember),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Gives every use its own Firestore listener, so a widget that attaches late
/// (like a bottom sheet) always receives the current value immediately.
class _LiveDoc extends StatefulWidget {
  const _LiveDoc({required this.ref, required this.builder});

  final DocumentReference<Map<String, dynamic>> ref;
  final AsyncWidgetBuilder<DocumentSnapshot<Map<String, dynamic>>> builder;

  @override
  State<_LiveDoc> createState() => _LiveDocState();
}

class _LiveDocState extends State<_LiveDoc> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _stream =
  widget.ref.snapshots();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: widget.builder,
    );
  }
}