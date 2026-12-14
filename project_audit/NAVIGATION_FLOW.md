# Navigation & Application Flow — PubSub Chat

All routing is managed by `GoRouter` in `lib/router/app_router.dart`, hosted by `_AppRouterHost` in `lib/main.dart`, and driven by `AuthProvider` as `refreshListenable`.

---

## 1. Application Startup & Authentication State
1. `main()` (`lib/main.dart`) calls `WidgetsFlutterBinding.ensureInitialized()` and awaits `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)` (from `lib/firebase_options.dart`).
2. `PubSubApp` mounts `MultiProvider` (`AuthProvider`, `ChannelProvider`) -> `_AppRouterHost`.
3. `AuthProvider._init()` subscribes to `FirebaseAuth.authStateChanges()`:
   - While `_isLoading == true`, `AppRouter.redirect` returns `null` (keeps initial route `'/'`, which renders `HomeScreen`'s loading spinner because `userModel == null`).
   - If Firebase user is `null`: `_userModel = null`, `_isLoading = false`, `AppRouter.redirect` sends user to `/login`.
   - If Firebase user exists: `_authService.streamUserProfile(user.uid)` opens a live Firestore listener on `users/{uid}`. Once the profile snapshot arrives, `_userModel` is populated, `_isLoading` becomes `false`, `NotificationService.initialize(uid)` runs, and `AppRouter.redirect` permits access to `/` (or restores `_pendingInvite` if a `/join/:id` link arrived before login).

---

## 2. Login & Registration Flows
- **Login**: `LoginScreen` (`/login`) -> validates form -> `AuthProvider.login()` -> `AuthService.signInWithEmailAndPassword()` -> checks `users/{uid}` `accountStatus != 'suspended'` -> `authStateChanges` updates `AuthProvider` -> `context.go('/')` or `AppRouter` redirects to `/`.
- **Registration**: `RegisterScreen` (`/register`) -> user picks `subscriber` or `publisher` via `SegmentedButton` -> `AuthProvider.register()` -> `AuthService.registerWithEmailAndPassword()` -> checks `users` for `username` uniqueness -> `createUserWithEmailAndPassword` -> writes `users/{uid}` -> redirects to `/`.
- **Password Reset**: `LoginScreen` -> `/forgot-password` (`ForgotPasswordScreen`) -> `AuthProvider.resetPassword()` -> `AuthService.sendPasswordResetEmail()` -> `context.pop()`.

---

## 3. Home Screen, Channels & Groups Flows
- **Home (`/` -> `HomeScreen`)**:
  - `IndexedStack` tabs:
    - Tab 0: `_ChannelsTab` (Publisher sees `My Channels` + `Explore Public`; Subscriber sees `Explore Public` only). AppBar actions navigate to `/rides` and `/search`. Publisher sees FAB `New Channel` -> `/create-channel`.
    - Tab 1 (Publisher only): `DashboardScreen` (aggregate metrics over `streamPublisherChannels`).
    - Last Tab: `ProfileScreen` (profile details, `displayName` edit, sign out).
- **Channel Creation (`/create-channel` -> `CreateChannelScreen`)**:
  - Calls `ChannelProvider.createChannel()` -> `FirestoreService.createChannel()` (batch creates `channels/{id}` + `members/{ownerId}`) -> `context.replace('/channel/$channelId')`.
- **Channel Detail & Chat (`/channel/:id` -> `ChannelDetailScreen`)**:
  - Streams `channels/{id}`, `members/{uid}`, and `messages` (limit 50).
  - Non-members see Join banner -> `ChannelProvider.joinChannel()` -> `FirestoreService.joinChannel()` transaction.
  - Authorized members/owner can send messages (`ChatService.sendChannelMessage()`), owner can pin/unpin (`togglePinMessage`), sender/owner can soft-delete (`deleteMessage`), member can leave, owner can delete channel.
  - AppBar group icon navigates to `/channel/:id/groups`.
- **Groups List (`/channel/:id/groups` -> `ChannelGroupsScreen`)**:
  - Streams `groups` where `channelId == id`. Channel owner sees `+` button -> `/channel/:id/create-group` (`CreateGroupScreen`).
  - Tapping a group opens `/group/:id` (`GroupChatScreen`).
- **Group Chat (`/group/:id` -> `GroupChatScreen`)**:
  - Streams `groups/{id}`, `members/{uid}`, and `messages` (limit 50). Supports join, leave, delete group, send message, delete message.

---

## 4. User Search & Private Messaging Flows
- **Search (`/search` -> `SearchScreen`)**:
  - On every text change (`onChanged`), calls `FirestoreService.searchUsers(query)` (`users` username prefix `.limit(20).get()`).
  - Tapping a user navigates to `/chat/user/:id` (`PrivateChatScreen`).
- **Private Chat (`/chat/user/:id` -> `PrivateChatScreen`)**:
  - `initState` -> `_initConversation()` fetches target `UserModel` (`AuthService.getUserProfile`) -> calls `ChatService.getOrCreateConversation()` (deterministic ID `sortedUid1_sortedUid2`) -> streams `conversations/{id}/messages` (limit 50) and sends via `ChatService.sendPrivateMessage()`.

---

## 5. Ride-Sharing & Live Location Flows
1. **Ride Discovery (`/rides` or `/join/:id` -> `RidesScreen`)**:
   - If arrived via `/join/:id` while logged out, `AppRouter` saves `/join/:id` in `_pendingInvite`, redirects to `/login`, then restores `/join/:id` after login.
   - `RidesScreen` pre-fills `_codeController` with `inviteId` (if present) and streams `rides` where `memberIds` arrayContains `uid`.
   - FloatingActionButton navigates to `/create-ride`.
2. **Ride Creation (`/create-ride` -> `CreateRideScreen`)**:
   - User taps OSM `FlutterMap` twice to pick `_start` (Pickup) and `_end` (Destination), enters optional title, taps `Create Ride`.
   - Calls `RideService.createRide()` -> writes `rides/{rideId}` with 2-point fallback `route` -> fires `unawaited(_updateRouteInBackground)` (OSRM HTTP GET + `rides/{rideId}.update({'route': ...})`) -> immediately calls `context.pushReplacement('/ride/$rideId')`.
3. **Ride Joining (`RidesScreen._joinRide`)**:
   - Extracts `rideId` from raw ID or `pubsubride://app/join/<id>` URI -> calls `RideService.join(rideId, uid)` transaction (checks `active == true`, `maxMembers`, appends `uid` to `memberIds`) -> `context.push('/ride/$rideId')`.
4. **Live Ride Tracking & Ride Chat (`/ride/:id` -> `RideScreen`)**:
   - `initState` opens `_rideSub` on `rides/{rideId}`.
   - When `active == true` transitions from false/null to true:
     - `_watchOtherLocations()`: Driver streams entire `rides/{rideId}/locations` collection; Passenger streams `rides/{rideId}/locations/{driverId}` document.
     - `_shareLocation()`: Checks GPS enabled & permissions via `Geolocator`, subscribes to `Geolocator.getPositionStream` (`distanceFilter: 10`), updates `_myLocation` and writes `rides/{rideId}/locations/{uid}`.
   - **Ride Chat**: `StreamBuilder` in `build()` streams `rides/{rideId}/messages` (`orderBy('sentAt', descending: true).limit(100)`). Submitting calls `_ride.collection('messages').add(...)`.
   - **Invite (Driver only)**: Copies `pubsubride://app/join/<rideId>` to clipboard and opens OS share sheet via `SharePlus.instance.share`.
5. **Ride Ending (`RideScreen._endRide`)**:
   - Driver confirms dialog -> `RideService.endRide(rideId)` sets `active: false`, `endedAt: serverTimestamp()`.
   - `_rideSub` receives `active != true` -> calls `_stopLocationSharing()` (cancels `_gpsSub` and `_locationSub`, clears markers) and shows `"This ride has ended."` banner.
