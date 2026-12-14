# File Index — PubSub Chat

Complete file-by-file index of all 43 files in `lib/`, plus test and key configuration files. Every entry is verified directly from source inspection.

---

## 1. Entry Points & Configuration

### `lib/main.dart`
- **Responsibility**: Application entry point, Firebase initialization, root `MultiProvider` setup, and single-instance `GoRouter` lifecycle host.
- **Classes / Functions**: `main()`, `PubSubApp`, `_AppRouterHost`, `_AppRouterHostState` (`didChangeDependencies`, `build`, `dispose`).
- **Depends on**: `firebase_options.dart`, `config/theme.dart`, `providers/auth_provider.dart`, `providers/channel_provider.dart`, `router/app_router.dart`, `firebase_core`, `provider`, `go_router`.
- **Depended on by**: Flutter runtime (`test/widget_test.dart` imports it, though `test/widget_test.dart` erroneously references `MyApp` instead of `PubSubApp`).
- **Firebase Access**: Calls `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)`.
- **Firestore Ops**: None directly.
- **Concerns**: None for `PubSubApp`, though Web/iOS/Desktop startup fails at `DefaultFirebaseOptions.currentPlatform` because `lib/firebase_options.dart` only configures Android.

### `lib/firebase_options.dart`
- **Responsibility**: FlutterFire CLI-generated platform Firebase configuration.
- **Classes / Functions**: `DefaultFirebaseOptions` (`currentPlatform`, `android`).
- **Depends on**: `firebase_core`, `flutter/foundation.dart`.
- **Depended on by**: `lib/main.dart`.
- **Firebase Access**: Provides Android `FirebaseOptions`.
- **Concerns**: Throws `UnsupportedError` for Web, iOS, macOS, Windows, Linux.

### `lib/config/firebase_options.dart`
- **Responsibility**: Unused leftover template Firebase configuration with placeholder demo values.
- **Classes / Functions**: `DefaultFirebaseOptions` (`currentPlatform`, `web`, `android`, `ios`).
- **Depends on**: `firebase_core`, `flutter/foundation.dart`.
- **Depended on by**: Nothing (dead code).
- **Concerns**: Confusing duplicate of `lib/firebase_options.dart`; referenced erroneously in `README.md`.

### `lib/config/constants.dart`
- **Responsibility**: Central constants for collection names, user roles, statuses, visibility, message types, pagination sizes, and validation bounds.
- **Classes / Functions**: `AppConstants` (static constants only).
- **Depends on**: None.
- **Depended on by**: `auth_service.dart`, `chat_service.dart`, `firestore_service.dart`, `notification_service.dart`, `register_screen.dart`.
- **Concerns**: `rides` collection and its subcollections (`locations`, `messages`) are NOT defined in `AppConstants`; `joinRequestsCollection`, `notificationsCollection`, `reportsCollection`, and pagination constants (`messagesPerPage`, etc.) are defined here but unused in `RideService` or UI.

### `lib/config/theme.dart`
- **Responsibility**: Material 3 light and dark `ThemeData` definitions.
- **Classes / Functions**: `ThemeConfig` (`lightTheme`, `darkTheme`, `_cardTheme`, `_appBarTheme`, `_inputDecorationTheme`, `_elevatedButtonTheme`, `_outlinedButtonTheme`).
- **Depends on**: `flutter/material.dart`.
- **Depended on by**: `lib/main.dart`.
- **Concerns**: Clean.

---

## 2. Models (`lib/models/`)

### `lib/models/user_model.dart`
- **Responsibility**: Data model for `users/{userId}` documents.
- **Classes / Functions**: `UserModel` (`fromMap`, `fromFirestore`, `toMap`, `toCreateMap`, `copyWith`, `_toDateTime`, `toString`).
- **Depends on**: `cloud_firestore`.
- **Depended on by**: `auth_service.dart`, `firestore_service.dart`, `chat_service.dart`, `auth_provider.dart`, `channel_provider.dart`, `home_screen.dart`, `search_screen.dart`, `private_chat_screen.dart`.
- **Concerns**: `toCreateMap()` uses `FieldValue.serverTimestamp()`. Note `fcmToken` and `fcmUpdatedAt` written by `NotificationService` are not modeled on `UserModel`.

### `lib/models/channel_model.dart`
- **Responsibility**: Data model for `channels/{channelId}` documents.
- **Classes / Functions**: `ChannelModel` (`fromMap`, `fromFirestore`, `toMap`, `toCreateMap`, `copyWith`, `_toDateTime`).
- **Depends on**: `cloud_firestore`.
- **Depended on by**: `firestore_service.dart`, `channel_provider.dart`, `home_screen.dart`, `channel_detail_screen.dart`, `dashboard_screen.dart`.
- **Concerns**: `fromFirestore` expects `DocumentSnapshot<Map<String, dynamic>>`. Clean.

### `lib/models/group_model.dart`
- **Responsibility**: Data model for `groups/{groupId}` documents.
- **Classes / Functions**: `GroupModel` (`fromMap`, `fromFirestore`, `toMap`, `toCreateMap`, `copyWith`, `_toDateTime`).
- **Depends on**: `cloud_firestore`.
- **Depended on by**: `firestore_service.dart`, `channel_provider.dart`, `channel_groups_screen.dart`, `group_chat_screen.dart`.
- **Concerns**: Clean.

### `lib/models/member_model.dart`
- **Responsibility**: Data model for `channels/{id}/members/{uid}` and `groups/{id}/members/{uid}`.
- **Classes / Functions**: `MemberModel` (`fromMap`, `fromFirestore`, `toMap`, `toCreateMap`, `copyWith`, `_toDateTime`).
- **Depends on**: `cloud_firestore`.
- **Depended on by**: `firestore_service.dart`.
- **Concerns**: Clean.

### `lib/models/message_model.dart`
- **Responsibility**: Data model for `messages` subcollections in channels, groups, and private conversations (not used by `RideScreen` ride chat, which reads raw `Map<String, dynamic>`).
- **Classes / Functions**: `MessageModel` (`fromMap`, `fromFirestore`, `toMap`, `toCreateMap`, `copyWith`, `_toDateTime`).
- **Depends on**: `cloud_firestore`.
- **Depended on by**: `chat_service.dart`, `message_bubble.dart`, `channel_detail_screen.dart`, `group_chat_screen.dart`, `private_chat_screen.dart`.
- **Concerns**: Clean.

### `lib/models/conversation_model.dart`
- **Responsibility**: Data model for `conversations/{conversationId}` 1-on-1 chats.
- **Classes / Functions**: `ConversationModel` (`fromMap`, `fromFirestore`, `toMap`, `toCreateMap`, `copyWith`, `_toDateTime`).
- **Depends on**: `cloud_firestore`.
- **Depended on by**: `chat_service.dart`.
- **Concerns**: Clean.

### `lib/models/join_request_model.dart`
- **Responsibility**: Data model for `joinRequests/{requestId}`.
- **Classes / Functions**: `JoinRequestModel` (`fromMap`, `fromFirestore`, `toMap`, `toCreateMap`, `copyWith`, `_toDateTime`).
- **Depends on**: `cloud_firestore`.
- **Depended on by**: None (dead/unwired model).
- **Concerns**: Not used anywhere in services or UI.

### `lib/models/report_model.dart`
- **Responsibility**: Data model for `reports/{reportId}`.
- **Classes / Functions**: `ReportModel` (`fromMap`, `fromFirestore`, `toMap`, `toCreateMap`, `copyWith`, `_toDateTime`).
- **Depends on**: `cloud_firestore`.
- **Depended on by**: None (dead/unwired model).
- **Concerns**: Not used anywhere in services or UI.

---

## 3. Services (`lib/services/`)

### `lib/services/auth_service.dart`
- **Responsibility**: Firebase Auth sign-in/up/out/password reset, `users` profile read/stream/create/update, and profile avatar upload to Firebase Storage.
- **Classes / Functions**: `AuthService` (`currentUser`, `authStateChanges`, `getCurrentUserProfile`, `streamUserProfile`, `getUserProfile`, `registerWithEmailAndPassword`, `signInWithEmailAndPassword`, `sendPasswordResetEmail`, `updateProfile`, `signOut`).
- **Depends on**: `firebase_auth`, `cloud_firestore`, `firebase_storage`, `config/constants.dart`, `models/user_model.dart`.
- **Depended on by**: `providers/auth_provider.dart`, `screens/chat/private_chat_screen.dart`.
- **Firebase / Firestore Ops**:
  - Auth: `createUserWithEmailAndPassword`, `signInWithEmailAndPassword`, `sendPasswordResetEmail`, `signOut`, `authStateChanges`.
  - Firestore `.get()`: `users` username uniqueness check (`limit(1)`), `getUserProfile`.
  - Firestore `.snapshots()`: `streamUserProfile` (`users/{uid}`).
  - Firestore `.set()` / `.update()`: `users/{uid}`.
  - Storage: `profiles/{uid}/avatar.jpg` (`putFile`, `getDownloadURL`).
- **Concerns**:
  - `registerWithEmailAndPassword` checks username uniqueness with a non-atomic `.get()` query before Auth user creation (race condition possible if two users register same username concurrently, and leaves orphaned Firebase Auth account if `.set()` fails).
  - Trusts `requestedRole` directly from client (`publisher` is set to `statusActive` immediately).
  - `updateProfile` uses `dart:io` `File`, incompatible with Flutter Web if image upload is ever exposed.

### `lib/services/firestore_service.dart`
- **Responsibility**: Channel CRUD, Group CRUD, atomic Channel/Group join & leave membership transactions, member streams, and username prefix search.
- **Classes / Functions**: `FirestoreService` (`streamPublicChannels`, `streamPublisherChannels`, `streamChannel`, `createChannel`, `updateChannel`, `deleteChannel`, `isChannelMember`, `streamChannelMembers`, `joinChannel`, `leaveChannel`, `removeChannelMember`, `streamChannelGroups`, `streamGroup`, `createGroup`, `updateGroup`, `deleteGroup`, `isGroupMember`, `streamGroupMembers`, `joinGroup`, `leaveGroup`, `removeGroupMember`, `searchUsers`).
- **Depends on**: `cloud_firestore`, `firebase_storage`, `config/constants.dart`, `models/channel_model.dart`, `models/group_model.dart`, `models/member_model.dart`, `models/user_model.dart`.
- **Depended on by**: `providers/channel_provider.dart`, `screens/home/search_screen.dart`.
- **Firebase / Firestore Ops**:
  - `.snapshots()` (unbounded): `streamPublicChannels`, `streamPublisherChannels`, `streamChannelMembers`, `streamChannelGroups`, `streamGroupMembers`.
  - `.snapshots()` (doc): `streamChannel`, `isChannelMember`, `streamGroup`, `isGroupMember`.
  - `.get()`: `createGroup` (checks parent channel), `searchUsers` (`limit(20)`).
  - Batch writes: `createChannel` (channel + owner member), `createGroup` (group + owner member).
  - Transactions: `joinChannel`, `leaveChannel`, `joinGroup`, `leaveGroup`.
  - `.update()` / `.delete()`: `updateChannel`, `deleteChannel`, `updateGroup`, `deleteGroup`.
  - Storage: `channels/{id}/cover.jpg` upload & rollback delete on error.
- **Concerns**:
  - **Unbounded queries** on `streamPublicChannels`, `streamPublisherChannels`, `streamChannelGroups`, `streamChannelMembers`, `streamGroupMembers`.
  - `joinChannel`, `leaveChannel`, `joinGroup`, `leaveGroup` update `memberCount` on parent `channels/{id}` / `groups/{id}` docs, which is **blocked by `firestore.rules`** for non-owners!
  - `deleteChannel` and `deleteGroup` leave orphaned `members`, `messages`, and `groups` subcollections/documents.

### `lib/services/chat_service.dart`
- **Responsibility**: Channel chat, group chat, private 1-on-1 conversations, soft-delete messages, and pin/unpin channel messages.
- **Classes / Functions**: `ChatService` (`streamChannelMessages`, `sendChannelMessage`, `streamGroupMessages`, `sendGroupMessage`, `streamUserConversations`, `streamConversationMessages`, `getOrCreateConversation`, `sendPrivateMessage`, `deleteMessage`, `togglePinMessage`).
- **Depends on**: `cloud_firestore`, `firebase_storage`, `config/constants.dart`, `models/conversation_model.dart`, `models/message_model.dart`, `models/user_model.dart`, `utils/helpers.dart`.
- **Depended on by**: `screens/channels/channel_detail_screen.dart`, `screens/groups/group_chat_screen.dart`, `screens/chat/private_chat_screen.dart`.
- **Firebase / Firestore Ops**:
  - `.snapshots()`: `streamChannelMessages` (`limit(50)`), `streamGroupMessages` (`limit(50)`), `streamConversationMessages` (`limit(50)`), `streamUserConversations` (no limit, unused).
  - `.get()` & `.set()`: `getOrCreateConversation` (`conversations/{convId}`).
  - Batch writes: `sendChannelMessage`, `sendGroupMessage`, `sendPrivateMessage`, `togglePinMessage`.
  - `.update()`: `deleteMessage`.
  - Storage: `putFile` for message images (currently unreachable from UI).
- **Concerns**:
  - `sendChannelMessage` and `sendGroupMessage` batch-update `messageCount` on parent `channels/{id}` / `groups/{id}`, which is **blocked by `firestore.rules`** for subscribers/non-owners!
  - `togglePinMessage` updates `pinnedMessageIds` array on the channel doc; unbounded pinning could grow that array.
  - `sendPrivateMessage` increments `unreadCounts.<recipientUid>` but no code ever resets unread counts to 0.

### `lib/services/notification_service.dart`
- **Responsibility**: Requests FCM permissions, gets device token, listens to token refresh, and writes `fcmToken` to `users/{uid}`.
- **Classes / Functions**: `NotificationService` (`initialize`, `_saveTokenToUser`).
- **Depends on**: `firebase_messaging`, `cloud_firestore`, `config/constants.dart`.
- **Depended on by**: `providers/auth_provider.dart`.
- **Firebase / Firestore Ops**:
  - FCM: `requestPermission`, `getToken`, `onTokenRefresh.listen`.
  - Firestore `.update()`: `users/{uid}` (`fcmToken`, `fcmUpdatedAt`).
- **Concerns**:
  - `onTokenRefresh.listen(...)` subscription is never stored or cancelled (memory/listener leak across user switches or re-init).
  - Silent `catch (_) {}` and `catch (e) {}` swallow errors without logging.
  - No foreground (`onMessage`) or notification-tap (`onMessageOpenedApp` / `getInitialMessage`) handlers.

### `lib/services/ride_service.dart`
- **Responsibility**: Road route calculation via OSRM HTTP API, creating rides in Firestore (`rides`), background route update, atomic ride join transaction, ending rides, and generating `pubsubride://app/join/<id>` invite links.
- **Classes / Functions**: Top-level `toLatLng`, `toGeo`, constants `inviteBase`, `defaultMaxMembers`; `RideService` (`rides`, `fetchRoute`, `_updateRouteInBackground`, `createRide`, `join`, `endRide`, `getInviteLink`).
- **Depends on**: `cloud_firestore`, `flutter/foundation.dart`, `http`, `latlong2`.
- **Depended on by**: `screens/rides/create_ride_screen.dart`, `screens/rides/rides_screen.dart`, `screens/rides/ride_screen.dart`.
- **Firebase / Firestore Ops**:
  - `.add()`: `rides` (creates ride with fallback 2-point `route`).
  - `.update()`: `rides/{rideId}` (`route` in background; `active: false, endedAt` in `endRide`).
  - Transaction: `join` reads `rides/{rideId}`, validates `active` and `maxMembers`, appends `uid` to `memberIds`.
  - External HTTP: `GET https://router.project-osrm.org/route/v1/driving/...` (12s timeout).
- **Concerns**:
  - Stores up to ~501 `GeoPoint` objects inside the `route` array field directly on `rides/{rideId}` documents (bloats document size and impacts list queries in `RidesScreen`).
  - `unawaited(_updateRouteInBackground(...))` runs silently even if user leaves or ends the ride immediately.
  - `endRide` does not validate caller identity client-side and relies on rules (which are missing for `rides`).

---

## 4. Providers (`lib/providers/`)

### `lib/providers/auth_provider.dart`
- **Responsibility**: Manages auth state, user profile stream, loading/error states, login/register/reset/updateProfile/logout, and triggers FCM initialization.
- **Classes / Functions**: `AuthProvider` (`_init`, `_initializeNotifications`, `login`, `_getFirebaseErrorMessage`, `register`, `resetPassword`, `updateProfile`, `logout`, `_setLoading`, `dispose`).
- **Depends on**: `firebase_auth`, `models/user_model.dart`, `services/auth_service.dart`, `services/notification_service.dart`.
- **Depended on by**: `main.dart`, `app_router.dart`, and almost all screens.
- **Concerns**:
  - Properly cancels `_authStateSub` and `_userSub` in `dispose()` and guards with `_disposed`.
  - If Firebase Auth succeeds but `users/{uid}` doc doesn't exist, `_userModel` stays `null` and `isAuthenticated` remains `false`, silently redirecting back to `/login`.
  - `login()` sets `_isLoading = false` before `_userSub` emits `_userModel` (brief window where `isLoading` flips).

### `lib/providers/channel_provider.dart`
- **Responsibility**: Thin `ChangeNotifier` proxy over `FirestoreService` for channels and groups.
- **Classes / Functions**: `ChannelProvider` (`getPublicChannels`, `getPublisherChannels`, `getChannel`, `isChannelMember`, `createChannel`, `joinChannel`, `leaveChannel`, `deleteChannel`, `getChannelGroups`, `getGroup`, `isGroupMember`, `createGroup`, `joinGroup`, `leaveGroup`, `deleteGroup`, `_setLoading`).
- **Depends on**: `models/channel_model.dart`, `models/group_model.dart`, `models/user_model.dart`, `services/firestore_service.dart`.
- **Depended on by**: `main.dart`, `home_screen.dart`, `dashboard_screen.dart`, `channel_detail_screen.dart`, `create_channel_screen.dart`, `channel_groups_screen.dart`, `create_group_screen.dart`, `group_chat_screen.dart`.
- **Concerns**:
  - `createChannel` and `createGroup` assign `_errorMessage = e.toString()` *after* `_setLoading(false)` (missing `notifyListeners()` after error assignment).
  - `joinChannel`, `leaveChannel`, `deleteChannel`, `joinGroup`, `leaveGroup`, `deleteGroup` catch exceptions and return `bool` (`false`), yet callers like `ChannelDetailScreen` ignore the returned `bool` and use `try/catch`, displaying false success SnackBars on failure!

---

## 5. Router (`lib/router/app_router.dart`)

### `lib/router/app_router.dart`
- **Responsibility**: Declarative `GoRouter` routing table, auth guard, and `_pendingInvite` preservation for `/join/:id`.
- **Classes / Functions**: `AppRouter` (`_pendingInvite`, `createRouter`).
- **Depends on**: `go_router`, `providers/auth_provider.dart`, all screen files except `dashboard_screen.dart` and `profile_screen.dart` (which are tabs in `HomeScreen`).
- **Depended on by**: `lib/main.dart`.
- **Concerns**:
  - `_pendingInvite` is a `static` field; clean enough for single-app instance, cleared once restored.
  - No `errorBuilder` route configured for unknown paths or malformed deep links.

---

## 6. Screens (`lib/screens/`)

### `lib/screens/auth/login_screen.dart`
- **Responsibility**: Email/password login form with navigation to register and forgot-password screens.
- **Classes / Functions**: `LoginScreen`, `_LoginScreenState` (`_handleLogin`, `dispose`, `build`).
- **Depends on**: `auth_provider.dart`, `helpers.dart`, `validators.dart`, `custom_button.dart`, `custom_text_field.dart`.

### `lib/screens/auth/register_screen.dart`
- **Responsibility**: Registration form with `SegmentedButton` allowing user to pick `subscriber` or `publisher`.
- **Classes / Functions**: `RegisterScreen`, `_RegisterScreenState` (`_handleRegister`, `dispose`, `build`).
- **Depends on**: `constants.dart`, `auth_provider.dart`, `helpers.dart`, `validators.dart`, `custom_button.dart`, `custom_text_field.dart`.

### `lib/screens/auth/forgot_password_screen.dart`
- **Responsibility**: Password reset email submission form.
- **Classes / Functions**: `ForgotPasswordScreen`, `_ForgotPasswordScreenState` (`_handleReset`, `dispose`, `build`).
- **Depends on**: `auth_provider.dart`, `helpers.dart`, `validators.dart`, `custom_button.dart`, `custom_text_field.dart`.

### `lib/screens/home/home_screen.dart`
- **Responsibility**: Main bottom-navigation shell (`IndexedStack` with Channels, Publisher Dashboard if publisher, and Profile) + `_ChannelsTab` (My Channels / Explore Public) + Rides/Search AppBar actions.
- **Classes / Functions**: `HomeScreen`, `_HomeScreenState`, `_ChannelsTab`, `_ChannelsTabState`, `_ChannelListStream`.
- **Depends on**: `auth_provider.dart`, `channel_provider.dart`, `channel_model.dart`, `user_model.dart`, `custom_avatar.dart`, `dashboard_screen.dart`, `profile_screen.dart`.
- **Concerns**:
  - `IndexedStack` keeps `DashboardScreen` mounted simultaneously with `_ChannelsTab`, creating duplicate active `streamPublisherChannels` listeners for publishers.
  - `_ChannelsTabState` caches streams in `initState()` based on `widget.user.role` without updating in `didUpdateWidget` if `role` changes.

### `lib/screens/home/search_screen.dart`
- **Responsibility**: Live search of users by `@username` prefix; tapping a result opens `/chat/user/:id`.
- **Classes / Functions**: `SearchScreen`, `_SearchScreenState` (`_onSearch`, `dispose`, `build`).
- **Depends on**: `user_model.dart`, `firestore_service.dart`, `custom_avatar.dart`.
- **Concerns**: No search debounce (fires Firestore `.get()` on every keystroke), no `try/catch`, no `mounted` check before `setState`, potential out-of-order response overwrite.

### `lib/screens/dashboard/dashboard_screen.dart`
- **Responsibility**: Publisher analytics overview (total channels, aggregate subscribers, aggregate messages) and channel list.
- **Classes / Functions**: `DashboardScreen`, `_DashboardScreenState` (`didChangeDependencies`, `build`), `_StatCard`.
- **Depends on**: `auth_provider.dart`, `channel_provider.dart`, `channel_model.dart`, `custom_avatar.dart`.
- **Concerns**: Duplicate `streamPublisherChannels` listener alongside `HomeScreen`'s `_ChannelsTab` due to `IndexedStack`.

### `lib/screens/profile/profile_screen.dart`
- **Responsibility**: Displays user info, allows editing `displayName`, and handles sign out.
- **Classes / Functions**: `ProfileScreen`, `_ProfileScreenState` (`initState`, `dispose`, `_handleSave`, `build`).
- **Depends on**: `auth_provider.dart`, `helpers.dart`, `validators.dart`, `custom_avatar.dart`, `custom_button.dart`, `custom_text_field.dart`.
- **Concerns**: `CustomTextField` has `validator: Validators.validateDisplayName` but there is **no `Form` widget**, so validation never runs! No UI for changing profile photo even though `AuthService.updateProfile` supports it.

### `lib/screens/channels/create_channel_screen.dart`
- **Responsibility**: Form to create a public/private channel with `subscriberMessagingEnabled` toggle.
- **Classes / Functions**: `CreateChannelScreen`, `_CreateChannelScreenState` (`_handleCreate`, `dispose`, `build`).
- **Depends on**: `auth_provider.dart`, `channel_provider.dart`, `helpers.dart`, `validators.dart`, `custom_button.dart`, `custom_text_field.dart`.

### `lib/screens/channels/channel_detail_screen.dart`
- **Responsibility**: Real-time channel chat screen; supports joining, leaving, deleting channel, sending messages, pinning/unpinning, deleting messages, and navigating to channel groups.
- **Classes / Functions**: `ChannelDetailScreen`, `_ChannelDetailScreenState` (`_sendMessage`, `_joinChannel`, `_handleMenuAction`, `_showMessageActions`, `dispose`, `build`).
- **Depends on**: `auth_provider.dart`, `channel_provider.dart`, `chat_service.dart`, `channel_model.dart`, `message_model.dart`, `helpers.dart`, `custom_avatar.dart`, `message_bubble.dart`.
- **Concerns**:
  - 3 nested `StreamBuilder`s created directly inside `build()` (`getChannel`, `isChannelMember`, `streamChannelMessages`) — every `setState` re-creates all streams!
  - `_joinChannel` and `_handleMenuAction` ignore the `bool` return values of `ChannelProvider`, falsely reporting success on failure.

### `lib/screens/groups/channel_groups_screen.dart`
- **Responsibility**: Lists groups belonging to a channel; owner can open CreateGroupScreen.
- **Classes / Functions**: `ChannelGroupsScreen` (`StatelessWidget`).
- **Depends on**: `auth_provider.dart`, `channel_provider.dart`, `group_model.dart`, `custom_avatar.dart`.
- **Concerns**: Nested `StreamBuilder`s created directly inside `build()`.

### `lib/screens/groups/create_group_screen.dart`
- **Responsibility**: Form to create a sub-group under a channel.
- **Classes / Functions**: `CreateGroupScreen`, `_CreateGroupScreenState` (`_handleCreate`, `dispose`, `build`).
- **Depends on**: `auth_provider.dart`, `channel_provider.dart`, `helpers.dart`, `validators.dart`, `custom_button.dart`, `custom_text_field.dart`.
- **Concerns**: `setState(() => _isLoading = false)` at line 55 lacks a `mounted` check before it (can throw if popped during await).

### `lib/screens/groups/group_chat_screen.dart`
- **Responsibility**: Real-time group chat, join/leave/delete group, delete message.
- **Classes / Functions**: `GroupChatScreen`, `_GroupChatScreenState` (`_sendMessage`, `_deleteMessage`, `dispose`, `build`).
- **Depends on**: `auth_provider.dart`, `channel_provider.dart`, `chat_service.dart`, `group_model.dart`, `message_model.dart`, `helpers.dart`, `custom_avatar.dart`, `message_bubble.dart`.
- **Concerns**:
  - 3 nested `StreamBuilder`s created directly inside `build()`.
  - `!snapshot.hasData` without `snapshot.hasError` check causes infinite spinner on stream errors.
  - `_sendMessage` / `joinGroup` / `leaveGroup` / `deleteGroup` lack error SnackBars when `ChannelProvider` returns `false` or `ChatService` throws.

### `lib/screens/chat/private_chat_screen.dart`
- **Responsibility**: 1-on-1 private chat between two users; initializes conversation document on load.
- **Classes / Functions**: `PrivateChatScreen`, `_PrivateChatScreenState` (`initState`, `_initConversation`, `dispose`, `_sendMessage`, `build`).
- **Depends on**: `auth_provider.dart`, `auth_service.dart`, `chat_service.dart`, `message_model.dart`, `user_model.dart`, `custom_avatar.dart`, `message_bubble.dart`.
- **Concerns**:
  - `_initConversation` has no `try/catch` and no `mounted` check before `setState`.
  - `_chatService.streamConversationMessages(_conversationId!)` is created inside `build()`.
  - `_sendMessage` lacks `try/catch`.

### `lib/screens/rides/rides_screen.dart`
- **Responsibility**: Displays user's active/ended rides and provides a form to join a ride by ID or `pubsubride://` invite link.
- **Classes / Functions**: `RidesScreen`, `_RidesScreenState` (`_uid`, `initState`, `_extractRideId`, `_joinRide`, `dispose`, `build`, `_buildJoinCard`).
- **Depends on**: `cloud_firestore`, `go_router`, `provider`, `auth_provider.dart`, `ride_service.dart`.
- **Concerns**:
  - Unbounded `rides` query (`where('memberIds', arrayContains: _uid).orderBy('createdAt', descending: true).snapshots()`) created directly inside `build()`.
  - Pulls full `rides` documents (each containing up to ~500 `GeoPoint`s in `route`).
  - Uses `userModel!.uid` force unwrap.

### `lib/screens/rides/create_ride_screen.dart`
- **Responsibility**: Interactive OpenStreetMap picker for pickup and destination points and ride creation.
- **Classes / Functions**: `CreateRideScreen`, `_CreateRideScreenState` (`_onMapTap`, `_createRide`, `_showMessage`, `_buildMarker`, `_coordinateText`, `dispose`, `build`, `_locationRow`).
- **Depends on**: `flutter_map`, `go_router`, `latlong2`, `provider`, `auth_provider.dart`, `ride_service.dart`.
- **Concerns**: No `try` around `FlutterMap` network tiles (if offline, tiles fail silently); `ScaffoldMessenger` called after `context` checks cleanly.

### `lib/screens/rides/ride_screen.dart`
- **Responsibility**: Live ride view with OSM route polyline, real-time GPS broadcasting (`geolocator`), remote participant location markers, ride chat (limit 100), invite link sharing (`share_plus`), and driver End Ride action.
- **Classes / Functions**: `RideScreen`, `_RideScreenState` (`_isDriver`, `initState`, `_watchOtherLocations`, `_shareLocation`, `_stopLocationSharing`, `_show`, `_invite`, `_sendMessage`, `_endRide`, `dispose`, `_marker`, `build`).
- **Depends on**: `cloud_firestore`, `flutter_map`, `geolocator`, `latlong2`, `provider`, `share_plus`, `auth_provider.dart`, `ride_service.dart`.
- **Concerns**:
  - Force-unwraps `userModel!` and `_data!['driverId'] as String`.
  - Creates `_ride.collection('messages')...snapshots()` directly inside `build()` — every GPS tick or remote location update triggers `setState` -> rebuilds `build()` -> recreates the Firestore messages stream!
  - `_watchOtherLocations` as driver opens unbounded `locations.snapshots()` listener.
  - `FlutterMap` uses `initialCameraFit` in `MapOptions` — when `route` updates in background from 2 points to 500 points, `initialCameraFit` does not re-fit, though the `PolylineLayer` updates.

---

## 7. Utilities & Widgets (`lib/utils/`, `lib/widgets/`)

### `lib/utils/helpers.dart`
- **Responsibility**: `timeago` formatting, avatar initials/color hashing, deterministic conversation ID generation (`uid1_uid2`), text truncation, SnackBar, and confirmation dialog.
- **Classes / Functions**: `Helpers`.
- **Concerns**: Clean.

### `lib/utils/validators.dart`
- **Responsibility**: Form validators for email, password, confirm password, display name, username, channel name, group name, description, and message.
- **Classes / Functions**: `Validators`.
- **Concerns**: `validatePassword` checks only length `>= 8` (no complexity check); `validateEmail` TLD `{2,4}` rejects longer valid TLDs like `.online` or `.museum`.

### `lib/widgets/custom_avatar.dart`
- **Responsibility**: Network avatar via `CachedNetworkImage` with deterministic colored initials fallback.
- **Classes / Functions**: `CustomAvatar`.
- **Concerns**: Does not set `memCacheWidth` / `memCacheHeight`, so high-resolution profile/channel photos decode at full size in memory.

### `lib/widgets/custom_button.dart`
- **Responsibility**: Reusable full-width Elevated/Outlined button with loading spinner.
- **Classes / Functions**: `CustomButton`.
- **Concerns**: Clean.

### `lib/widgets/custom_text_field.dart`
- **Responsibility**: Reusable `TextFormField` wrapper.
- **Classes / Functions**: `CustomTextField`.
- **Concerns**: Clean.

### `lib/widgets/message_bubble.dart`
- **Responsibility**: Renders `system`, `image`, and `text` messages with sender avatar, pinned badge, edited indicator, and `timeago` timestamp.
- **Classes / Functions**: `MessageBubble`.
- **Concerns**: Uses deprecated `withOpacity(0.7)` (minor deprecation warning); `CachedNetworkImage` has no `memCacheWidth`/`memCacheHeight`.

---

## 8. Tests (`test/`)

### `test/widget_test.dart`
- **Responsibility**: Intended widget smoke test.
- **Concerns**: **Broken** — references removed `MyApp()` from Flutter's starter template instead of `PubSubApp`, and has no Firebase mock setup.
