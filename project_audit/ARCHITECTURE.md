# Application Architecture — PubSub Chat

## 1. Architectural Overview

The application follows a **4-layer Flutter architecture** (`UI/Screens -> State Providers -> Services -> Firebase/External APIs`) backed by shared data models and utilities:

```text
+-------------------------------------------------------------------------+
|                           Presentation Layer                            |
|  lib/screens/ (Auth, Home, Search, Channels, Groups, Chat, Dashboard,   |
|                Profile, Rides)                                          |
|  lib/widgets/ (CustomAvatar, CustomButton, CustomTextField,             |
|                MessageBubble)                                           |
+-----------------------------------+-------------------------------------+
                                    |  Reads/watches Providers OR calls
                                    |  Services directly (mixed pattern)
+-----------------------------------v-------------------------------------+
|                       Navigation & State Layer                          |
|  lib/router/app_router.dart (GoRouter + AuthProvider redirect guard)    |
|  lib/providers/auth_provider.dart (Auth, Profile Stream, FCM init)      |
|  lib/providers/channel_provider.dart (Proxy for Channel/Group ops)      |
+-----------------------------------+-------------------------------------+
                                    |
+-----------------------------------v-------------------------------------+
|                         Service / Data Layer                            |
|  AuthService   FirestoreService   ChatService   NotificationService     |
|  RideService (Firestore + OSRM HTTP REST)                               |
+-----------------------------------+-------------------------------------+
                                    |
+-----------------------------------v-------------------------------------+
|                         Models & Utilities                              |
|  lib/models/ (8 models; 2 unused: JoinRequestModel, ReportModel)        |
|  lib/utils/ (Helpers, Validators)  |  lib/config/ (Constants, Theme)    |
+-----------------------------------+-------------------------------------+
                                    |
+-----------------------------------v-------------------------------------+
|                     External Backends & Device APIs                     |
|  Firebase Auth | Cloud Firestore | Firebase Storage | FCM               |
|  OSRM Route API (router.project-osrm.org) | OSM Tiles | Geolocator      |
+-------------------------------------------------------------------------+
```

---

## 2. State Management & Data Flow Patterns

### Provider Usage (`provider` package)
Two `ChangeNotifier` providers are registered at the root in `lib/main.dart`:
1. **`AuthProvider`**:
   - Holds global session state (`_userModel`, `_isLoading`, `_errorMessage`).
   - Subscribes to `FirebaseAuth.authStateChanges()` and chains a `users/{uid}` Firestore `.snapshots()` subscription.
   - Passed as `refreshListenable` to `GoRouter` so auth state transitions trigger route redirects automatically.
   - Triggers `NotificationService.initialize(uid)` once per UID upon profile load.
2. **`ChannelProvider`**:
   - Stateless proxy over `FirestoreService` (holds no cached channel/group lists; only `_isLoading` and `_errorMessage`).
   - Exposes `Stream<List<ChannelModel>>`, `Stream<List<GroupModel>>`, and `Stream<bool>` directly to UI `StreamBuilder`s.

### Inconsistency: Direct Service Instantiation in Screens
While Channels and Groups go through `ChannelProvider`, other features bypass providers and instantiate services directly inside `State` classes:
- `ChannelDetailScreen`, `GroupChatScreen`, and `PrivateChatScreen` instantiate `ChatService()` directly.
- `PrivateChatScreen` instantiates `AuthService()` directly.
- `SearchScreen` instantiates `FirestoreService()` directly.
- `RidesScreen`, `CreateRideScreen`, and `RideScreen` instantiate `RideService()` directly (with `RideScreen` also accessing `RideService().rides.doc(...)` directly in `build` and `initState`).

### Stream Subscription Pattern
Most screens use `StreamBuilder` without caching the `Stream` object in `initState()` or `didChangeDependencies()` (exceptions: `HomeScreen._ChannelsTabState` caches its channel streams in `initState()`, and `DashboardScreen` caches its stream in `didChangeDependencies()`). Everywhere else (`ChannelDetailScreen`, `GroupChatScreen`, `ChannelGroupsScreen`, `PrivateChatScreen`, `RidesScreen`, `RideScreen`), Firestore `.snapshots()` streams are instantiated directly inside `build()`.

---

## 3. Dependency Graph Summary

- **Entry & Routing**: `main.dart` -> `AppRouter` -> all screen widgets.
- **Auth Hub**: `AuthProvider` -> `AuthService` -> `UserModel` + `NotificationService`. Every authenticated screen reads `AuthProvider` for the current `UserModel`.
- **Pub-Sub Domain**: `ChannelProvider` -> `FirestoreService` -> `ChannelModel`, `GroupModel`, `MemberModel`, `UserModel`.
- **Messaging Domain**: `ChatService` -> `MessageModel`, `ConversationModel`, `UserModel`, `Helpers`.
- **Ride-Sharing & Live Tracking Domain**: `RideService` (no `RideModel` class; operates on raw `Map<String, dynamic>` and `GeoPoint` / `LatLng` helpers `toGeo`/`toLatLng`).

---

## 4. Architectural Gaps & Incomplete Features

1. **Unimplemented / Orphaned Models & Constants**:
   - `JoinRequestModel`, `ReportModel`, `AppConstants.joinRequestsCollection`, `AppConstants.reportsCollection`, `AppConstants.notificationsCollection`, and pagination constants exist in code with no corresponding service methods or UI screens.
2. **Unwired Service Capabilities**:
   - `FirestoreService.streamChannelMembers`, `streamGroupMembers`, `updateChannel`, `updateGroup`, `removeChannelMember`, `removeGroupMember` have no UI callers.
   - `ChatService.streamUserConversations` has no UI inbox screen.
   - Image attachments (`image_picker` in `pubspec.yaml`, `imageFile` params in `AuthService.updateProfile` and `ChatService.send*Message`) have no UI triggers.
3. **Cross-Platform Readiness**:
   - `lib/firebase_options.dart` only defines `android`.
   - `AuthService`, `FirestoreService`, and `ChatService` import `dart:io` `File`, which does not work on Flutter Web.
4. **No Automated Test Coverage**:
   - `test/widget_test.dart` is the broken default starter test (`MyApp`).
