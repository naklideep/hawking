# Performance & Crash Investigation Audit — PubSub Chat

This document investigates the observed Android runtime errors and slow ride creation using evidence verified in the project source code (`lib/` and `pubspec.lock`).

**Observed Android Logs:**
- `E/CursorWindow: Failed alloc newOffset`
- `E/CursorWindow: Failed NO_MEMORY`
- `I/SQLiteConnection: Long db operation`
- `F/libc: shadow stack read-write mprotect failed: Out of memory`
- **Reported Symptom**: Slow ride creation.

---

## 1. Confirmed Code Issues Driving SQLite / CursorWindow / Memory Pressure

### 1.1 `StreamBuilder` Streams Created Directly Inside `build()` (High Listener & SQLite Churn)
In Flutter, creating a Firestore `.snapshots()` stream inside `build()` causes `StreamBuilder` to receive a new `Stream` instance on every widget rebuild, unsubscribing and re-subscribing the native Firestore listener (and re-reading Firestore's Android SQLite persistence cache via `CursorWindow`).

**Confirmed locations creating `.snapshots()` inside `build()`:**
1. **`lib/screens/rides/ride_screen.dart` (lines 528–532)**:
   - Creates `_ride.collection('messages').orderBy('sentAt', descending: true).limit(100).snapshots()` inside `build()`.
   - Every GPS update (`_myLocation` `setState` at line 175), every remote location update (`_others` `setState` at lines 105/122), every `_sending` toggle, and every `_notice` update triggers `build()` and **re-subscribes the 100-message Firestore stream repeatedly** while driving/tracking!
2. **`lib/screens/rides/rides_screen.dart` (lines 96–99)**:
   - Creates `_service.rides.where('memberIds', arrayContains: _uid).orderBy('createdAt', descending: true).snapshots()` inside `build()`.
3. **`lib/screens/channels/channel_detail_screen.dart` (lines 277, 300, 418)**:
   - Three nested `StreamBuilder`s (`getChannel`, `isChannelMember`, `streamChannelMessages`) all created inside `build()`, so any `setState` (`_isSending`, `_isJoining`, `_isProcessingAction`) tears down and re-subscribes all three listeners.
4. **`lib/screens/groups/group_chat_screen.dart` (lines 58, 68, 150)**:
   - Three nested `StreamBuilder`s inside `build()`.
5. **`lib/screens/groups/channel_groups_screen.dart` (lines 21, 39)** & **`lib/screens/chat/private_chat_screen.dart` (line 119)**:
   - Streams created inside `build()`.

### 1.2 Large `route` Arrays Stored in Top-Level `rides` Documents + Unbounded `RidesScreen` Query
- `lib/services/ride_service.dart` (`_updateRouteInBackground`, lines 120–122) writes up to **~501 `GeoPoint` objects** directly into the `route` array field of `rides/{rideId}`.
- `lib/screens/rides/rides_screen.dart` (lines 96–99) runs an **unbounded** query (no `.limit()`) on `rides` (`memberIds arrayContains _uid`) inside `build()`.
- **Impact**: Every historical ride (active or ended) with its ~500-point `route` array is fetched, stored in Firestore's Android SQLite offline persistence database, and read across Android's `CursorWindow` whenever `RidesScreen` builds or rebuilds—even though `RidesScreen` never uses `route`! Large documents and unbounded collection scans directly increase `SQLiteConnection` operation duration and `CursorWindow` allocation pressure.

### 1.3 Duplicate & Unbounded Listeners in `HomeScreen` / `DashboardScreen`
- `HomeScreen` (`lib/screens/home/home_screen.dart:53`) uses `IndexedStack` containing `_ChannelsTab`, `DashboardScreen` (for publishers), and `ProfileScreen`.
- Because `IndexedStack` keeps all tab children mounted simultaneously:
  - `_ChannelsTabState` opens `streamPublisherChannels(user.uid)` (`initState`).
  - `DashboardScreen` ALSO opens `streamPublisherChannels(user.uid)` (`didChangeDependencies`).
  - Thus, publishers maintain **two duplicate unbounded listeners** on their channels, plus `_ChannelsTabState`'s **unbounded** `streamPublicChannels()`.
- Other unbounded stream methods in services (not currently wired in UI, but hazardous if wired): `streamChannelMembers`, `streamGroupMembers`, `streamUserConversations`.

### 1.4 Uncancelled `onTokenRefresh` Stream Subscription
- `lib/services/notification_service.dart` (line 24): `_fcm.onTokenRefresh.listen(...)` never stores or cancels the `StreamSubscription`. If `initialize` runs again after a retry or account switch, duplicate listeners accumulate.

### 1.5 Unthrottled Search Queries
- `lib/screens/home/search_screen.dart` (line 53): `onChanged: _onSearch` triggers a Firestore `.get()` on every single keystroke with no debounce.

---

## 2. Assessment of the Native Android Errors (Confirmed vs. Possible Causes)

| Android Log | Confirmed Code Evidence | Possible / Contributing Causes (Require Device Profiling to Verify) |
| :--- | :--- | :--- |
| `I/SQLiteConnection: Long db operation` | `cloud_firestore` Android persistence uses SQLite. Unbounded queries (`RidesScreen`, `streamPublicChannels`, `streamPublisherChannels`), large 500-GeoPoint `route` arrays in `rides`, and repeated `StreamBuilder` re-subscriptions inside `build()` force frequent large SQLite reads/writes. | `flutter_cache_manager` / `sqflite_android` (transitive dependency of `cached_network_image`) also uses SQLite. |
| `E/CursorWindow: Failed alloc newOffset` / `Failed NO_MEMORY` | Reading large or many Firestore documents (such as unbounded `rides` docs each holding ~500 `GeoPoint`s) through Android's `CursorWindow` when native memory is constrained. | Default Firestore Android offline cache size + accumulated historical documents in `rides` / `channels` / `messages`. |
| `F/libc: shadow stack read-write mprotect failed: Out of memory` | Cannot be attributed to a single Dart line without native memory profiling (`adb logcat` / Android Profiler). | Native virtual/physical memory exhaustion from combining: `FlutterMap` (OSM tile downloads + bitmap caches), frequent full-tree `RideScreen` rebuilds during GPS ticks, `CachedNetworkImage` without `memCacheWidth`/`memCacheHeight`, and Firestore SDK/SQLite/OkHttp thread & buffer allocations on device `CPH2487`. |

---

## 3. Why Ride Creation Can Be Slow

In `lib/services/ride_service.dart` (`createRide`, lines 133–168), OSRM route fetching is already offloaded via `unawaited(_updateRouteInBackground(...))`. **Confirmed and likely reasons ride creation still feels slow:**

1. **`await rides.add(...)` waits for server commit confirmation** (`ride_service.dart:148`): Unlike an offline/local-first write, `await rides.add(...)` suspends `CreateRideScreen` (`Creating ride...` spinner) until Firestore's remote server acknowledges the write over the mobile network.
2. **Firestore SDK / SQLite lock contention**: `RidesScreen` remains mounted underneath `CreateRideScreen` with its unbounded `rides` snapshot listener (fetching full 500-GeoPoint routes). Heavy SQLite/Firestore persistence activity can delay write execution.
3. **Heavy post-creation transition (`RideScreen`)**: Immediately upon `rides.add` resolving, `CreateRideScreen` calls `context.pushReplacement('/ride/$rideId')`, which simultaneously:
   - Opens `RideScreen`'s `FlutterMap` (network OSM tiles), `_rideSub`, `_watchOtherLocations`, `_shareLocation` (`Geolocator` permission + GPS stream), and `messages` stream (100 docs);
   - While `_updateRouteInBackground` concurrently queries `router.project-osrm.org` (up to 12s timeout) and writes up to 501 `GeoPoint`s back to `rides/{rideId}`, triggering an immediate heavy snapshot update and map rebuild on `RideScreen`.
4. **Missing `INTERNET` permission in release `AndroidManifest.xml`**: Only affects release builds (debug builds inherit `INTERNET` from `src/debug/AndroidManifest.xml`), where network calls would fail rather than simply run slowly.
