# Master Audit Index — PubSub Chat

Master reference linking all audit documentation generated for **PubSub Chat** (`pubsub_chat`, Flutter + Firebase).

---

## Audit Documents

1. **[PROJECT_STRUCTURE.md](PROJECT_STRUCTURE.md)**
   Complete repository directory tree (`lib/`, `android/`, `ios/`, `web/`, `test/`), missing config files, and platform notes.
2. **[FILE_INDEX.md](FILE_INDEX.md)**
   File-by-file breakdown of all 43 `lib/` files + test/config files: responsibilities, classes/functions, dependencies, Firestore usage, and per-file concerns.
3. **[ARCHITECTURE.md](ARCHITECTURE.md)**
   4-layer architecture overview, Provider vs. direct-service usage, stream lifecycle patterns, and unwired/incomplete features.
4. **[FIREBASE_MAP.md](FIREBASE_MAP.md)**
   Complete mapping of Firebase Auth, Firestore collections/subcollections, Storage, FCM, every `.get()`, `.snapshots()`, batch, transaction, and required composite indexes.
5. **[NAVIGATION_FLOW.md](NAVIGATION_FLOW.md)**
   `GoRouter` navigation graph and end-to-end user journeys (startup, auth, channels, groups, private chat, search, ride creation/joining/tracking/chat/ending).
6. **[PERFORMANCE_AUDIT.md](PERFORMANCE_AUDIT.md)**
   Investigation of Android `CursorWindow` / `SQLiteConnection` / `OOM` logs and slow ride creation, separating confirmed code bottlenecks from potential/unverified native causes.
7. **[SECURITY_AUDIT.md](SECURITY_AUDIT.md)**
   Line-by-line review of `firestore.rules`, client-side gaps, broken rule-vs-client mismatches, and Android manifest permission omissions.
8. **[DEPENDENCIES.md](DEPENDENCIES.md)**
   Inventory of `pubspec.yaml` and `pubspec.lock` packages, usage locations, unused packages, and SQLite-related transitive dependencies.

---

## Key Audit Highlights at a Glance

- **Scope Inspected**: 43 Dart files in `lib/`, 1 test file, 6 root config/doc files, and Android/iOS/Web native configurations.
- **Confirmed Breaking Rule/Code Mismatches**:
  1. `firestore.rules` has **no rules for `rides`**, `rides/{id}/locations`, or `rides/{id}/messages`.
  2. `firestore.rules` blocks non-owners from updating `channels/{id}` and `groups/{id}`, which breaks `joinChannel`, `leaveChannel`, `joinGroup`, `leaveGroup`, `sendChannelMessage`, and `sendGroupMessage` (all of which increment/decrement parent `memberCount` or `messageCount`).
  3. `firestore.rules` allows any authenticated user to read private channels/groups/messages, write to any channel/group without membership, and write into other users' `conversations/{id}/messages`.
- **Confirmed Performance & Memory Anti-Patterns**:
  1. Firestore `.snapshots()` streams created directly inside `build()` across `RideScreen`, `RidesScreen`, `ChannelDetailScreen`, `GroupChatScreen`, `ChannelGroupsScreen`, and `PrivateChatScreen` (causes repeated listener teardown/recreation on every `setState`, e.g., every GPS tick in `RideScreen`).
  2. Unbounded `rides` query in `RidesScreen` fetching full documents containing ~500-`GeoPoint` `route` arrays.
  3. Unbounded `streamPublicChannels` and duplicated unbounded `streamPublisherChannels` kept alive simultaneously by `HomeScreen`'s `IndexedStack`.
- **Platform & Build Gaps**:
  1. `android/app/src/main/AndroidManifest.xml` is missing `INTERNET`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `POST_NOTIFICATIONS`, and `pubsubride://` deep-link intent-filters.
  2. `test/widget_test.dart` fails to compile (`MyApp` does not exist).
  3. Duplicate unused `lib/config/firebase_options.dart`; active `lib/firebase_options.dart` only supports Android.
