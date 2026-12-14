# Firebase & Firestore Architecture Map — PubSub Chat

This document maps every Firebase service and Cloud Firestore collection/subcollection referenced in source code.

> **Verification Note**: All collections, fields, queries, listeners, and writes below are **confirmed in application source code and/or `firestore.rules`**. Because no live Firebase Firestore database instance was queried during this static audit, **which collections currently contain production documents in project `hawking-9af06` could not be verified** from source code alone.

---

## 1. Firebase Services Used

| Service | Package | Files Using It | Status |
| :--- | :--- | :--- | :--- |
| **Firebase Core** | `firebase_core` | `main.dart`, `firebase_options.dart` | Configured for Android (`hawking-9af06`); Web/iOS/Desktop unconfigured in `lib/firebase_options.dart`. |
| **Firebase Auth** | `firebase_auth` | `auth_service.dart`, `auth_provider.dart` | Email/password sign-in, registration, password reset, `authStateChanges`, `updateDisplayName`, `updatePhotoURL`. |
| **Cloud Firestore** | `cloud_firestore` | `auth_service.dart`, `firestore_service.dart`, `chat_service.dart`, `notification_service.dart`, `ride_service.dart`, `rides_screen.dart`, `ride_screen.dart` | Primary database. Default Android SQLite offline persistence (not explicitly configured/disabled). |
| **Firebase Storage** | `firebase_storage` | `auth_service.dart`, `firestore_service.dart`, `chat_service.dart` | Avatar, channel cover, and message image upload/delete methods exist; **none are currently reachable from UI** (`imageFile` is always omitted). |
| **Firebase Cloud Messaging** | `firebase_messaging` | `notification_service.dart` | Requests permission, fetches token, listens to `onTokenRefresh`, writes `fcmToken` to `users/{uid}`. No foreground/tap handlers or Cloud Functions backend present. |

---

## 2. Firestore Collection & Subcollection Schema (Code-Derived)

### A. `users/{userId}`
- **Model**: `UserModel` (`lib/models/user_model.dart`)
- **Fields written by `AuthService`**: `uid` (`string`), `displayName` (`string`), `username` (`string`, lowercase), `email` (`string`), `photoURL` (`string?`), `role` (`'publisher' | 'subscriber'`), `accountStatus` (`'active'`), `createdAt` (`Timestamp`), `updatedAt` (`Timestamp`).
- **Fields written by `NotificationService`**: `fcmToken` (`string`), `fcmUpdatedAt` (`Timestamp`).

### B. `channels/{channelId}`
- **Model**: `ChannelModel` (`lib/models/channel_model.dart`)
- **Fields**: `id`, `name`, `description`, `ownerId`, `ownerName`, `imageUrl`, `visibility` (`'public' | 'private'`), `subscriberMessagingEnabled` (`bool`), `subscriberInvitationsEnabled` (`bool`), `memberCount` (`int`), `messageCount` (`int`), `pinnedMessageIds` (`List<String>`), `createdAt` (`Timestamp`), `updatedAt` (`Timestamp`).
- **Subcollection `channels/{channelId}/members/{userId}`** (`MemberModel`):
  - Fields: `userId`, `displayName`, `photoURL`, `role` (`'admin' | 'member'`), `status` (`'active'`), `joinedAt` (`Timestamp`), `addedBy` (`string?`).
- **Subcollection `channels/{channelId}/messages/{messageId}`** (`MessageModel`):
  - Fields: `id`, `senderId`, `senderName`, `senderPhotoUrl`, `content`, `type` (`'text' | 'image' | 'file' | 'system'`), `createdAt` (`Timestamp`), `editedAt` (`Timestamp?`), `isEdited`, `isPinned`, `isDeleted`, `replyToMessageId`, `imageUrl`, `fileName`, `metadata`.

### C. `groups/{groupId}`
- **Model**: `GroupModel` (`lib/models/group_model.dart`)
- **Fields**: `id`, `name`, `description`, `channelId`, `ownerId`, `imageUrl`, `visibility`, `memberMessagingEnabled` (`bool`), `memberCount` (`int`), `messageCount` (`int`), `createdAt` (`Timestamp`), `updatedAt` (`Timestamp`).
- **Subcollection `groups/{groupId}/members/{userId}`** (`MemberModel`): Same fields as channel members.
- **Subcollection `groups/{groupId}/messages/{messageId}`** (`MessageModel`): Same fields as channel messages.

### D. `conversations/{conversationId}` (ID = sorted `uid1_uid2`)
- **Model**: `ConversationModel` (`lib/models/conversation_model.dart`)
- **Fields**: `id`, `participantIds` (`List<String>`), `participantNames` (`Map<String, String>`), `participantPhotos` (`Map<String, String?>`), `lastMessage` (`string?`), `lastMessageAt` (`Timestamp?`), `unreadCounts` (`Map<String, int>`), `createdAt` (`Timestamp`).
- **Subcollection `conversations/{conversationId}/messages/{messageId}`** (`MessageModel`): Same fields as channel messages.

### E. `rides/{rideId}` (No Dart model class; raw `Map<String, dynamic>`)
- **Fields**: `title` (`string`), `driverId` (`string`), `memberIds` (`List<String>`), `start` (`GeoPoint`), `end` (`GeoPoint`), `route` (`List<GeoPoint>`, initially 2 points, updated in background by OSRM up to ~501 points), `active` (`bool`), `maxMembers` (`int`, default `4`), `createdAt` (`Timestamp`), `endedAt` (`Timestamp`, added on `endRide`).
- **Subcollection `rides/{rideId}/locations/{userId}`**:
  - Fields: `point` (`GeoPoint`), `name` (`string`), `updatedAt` (`Timestamp`).
- **Subcollection `rides/{rideId}/messages/{messageId}`**:
  - Fields: `senderId` (`string`), `name` (`string`), `text` (`string`), `sentAt` (`Timestamp`). *(Note: uses `text`/`name`/`sentAt` instead of `MessageModel`'s `content`/`senderName`/`createdAt`.)*

### F. Defined in `constants.dart` / `firestore.rules` / `models/`, NOT written/read by app code
- `joinRequests/{requestId}` (`JoinRequestModel`)
- `reports/{reportId}` (`ReportModel`)
- `notifications` (`AppConstants.notificationsCollection` — not in `firestore.rules` either)

---

## 3. Complete Inventory of Firestore Operations

### `.get()` Operations (One-time Reads)
1. `AuthService.registerWithEmailAndPassword` (`auth_service.dart:45-49`): `users` where `username == ...` `.limit(1).get()`
2. `AuthService.getUserProfile` (`auth_service.dart:32`): `users/{uid}.get()`
3. `FirestoreService.createGroup` (`firestore_service.dart:365`): `channels/{channelId}.get()`
4. `FirestoreService.searchUsers` (`firestore_service.dart:576-587`): `users` prefix range query on `username` `.limit(20).get()`
5. `ChatService.getOrCreateConversation` (`chat_service.dart:151`): `conversations/{convId}.get()`

### `.snapshots()` Listeners (Real-time Streams)
| Method / Location | Target | `.limit()`? | Lifecycle / Notes |
| :--- | :--- | :--- | :--- |
| `AuthService.streamUserProfile` | `users/{uid}` | Doc | Held by `AuthProvider._userSub`; cancelled on auth change & `dispose`. |
| `FirestoreService.streamPublicChannels` | `channels` (`visibility == 'public'`, orderBy `createdAt desc`) | **NO** | Cached in `_ChannelsTabState.initState`; kept alive by `IndexedStack`. |
| `FirestoreService.streamPublisherChannels` | `channels` (`ownerId == uid`, orderBy `createdAt desc`) | **NO** | **Duplicated** for publishers: active in both `_ChannelsTabState` AND `DashboardScreen` inside `IndexedStack`. |
| `FirestoreService.streamChannel` | `channels/{channelId}` | Doc | Created inside `build()` of `ChannelDetailScreen` and `ChannelGroupsScreen`. |
| `FirestoreService.isChannelMember` | `channels/{channelId}/members/{uid}` | Doc | Created inside `build()` of `ChannelDetailScreen`. |
| `FirestoreService.streamChannelMembers` | `channels/{id}/members` (`status == 'active'`) | **NO** | Currently unused in UI. |
| `FirestoreService.streamChannelGroups` | `groups` (`channelId == id`, orderBy `createdAt desc`) | **NO** | Created inside `build()` of `ChannelGroupsScreen`. |
| `FirestoreService.streamGroup` | `groups/{groupId}` | Doc | Created inside `build()` of `GroupChatScreen`. |
| `FirestoreService.isGroupMember` | `groups/{groupId}/members/{uid}` | Doc | Created inside `build()` of `GroupChatScreen`. |
| `FirestoreService.streamGroupMembers` | `groups/{id}/members` (`status == 'active'`) | **NO** | Currently unused in UI. |
| `ChatService.streamChannelMessages` | `channels/{id}/messages` (orderBy `createdAt desc`) | `50` | Created inside `build()` of `ChannelDetailScreen`. |
| `ChatService.streamGroupMessages` | `groups/{id}/messages` (orderBy `createdAt desc`) | `50` | Created inside `build()` of `GroupChatScreen`. |
| `ChatService.streamUserConversations` | `conversations` (`participantIds` arrayContains, orderBy `lastMessageAt desc`) | **NO** | Currently unused in UI. |
| `ChatService.streamConversationMessages` | `conversations/{id}/messages` (orderBy `createdAt desc`) | `50` | Created inside `build()` of `PrivateChatScreen`. |
| `RidesScreen.build` | `rides` (`memberIds` arrayContains, orderBy `createdAt desc`) | **NO** | Created inside `build()`; downloads full 500-point `route` arrays for every ride! |
| `RideScreen.initState` (`_rideSub`) | `rides/{rideId}` | Doc | Cancelled in `dispose()`. |
| `RideScreen._watchOtherLocations` (driver) | `rides/{rideId}/locations` | **NO** | Cancelled on ride end / `dispose()`; bounded indirectly if `maxMembers == 4`. |
| `RideScreen._watchOtherLocations` (passenger) | `rides/{rideId}/locations/{driverId}` | Doc | Cancelled on ride end / `dispose()`. |
| `RideScreen.build` | `rides/{rideId}/messages` (orderBy `sentAt desc`) | `100` | Created inside `build()`; recreated on every `setState` (every GPS/location update!). |

### Write Operations (`.add()`, `.set()`, `.update()`, `.delete()`, Batch, Transaction)
- **`.add()`**:
  - `RideService.createRide` -> `rides`
  - `RideScreen._sendMessage` -> `rides/{rideId}/messages`
- **`.set()`**:
  - `AuthService.registerWithEmailAndPassword` -> `users/{uid}`
  - `ChatService.getOrCreateConversation` -> `conversations/{convId}`
  - `RideScreen._shareLocation` (on GPS change >= 10m) -> `rides/{rideId}/locations/{uid}`
- **`.update()`**:
  - `AuthService.updateProfile` -> `users/{uid}`
  - `NotificationService._saveTokenToUser` -> `users/{uid}` (`fcmToken`)
  - `FirestoreService.updateChannel` -> `channels/{id}` (unused)
  - `FirestoreService.updateGroup` -> `groups/{id}` (unused)
  - `ChatService.deleteMessage` -> `channels/{id}/messages/{msgId}` or `groups/{id}/messages/{msgId}`
  - `RideService._updateRouteInBackground` -> `rides/{rideId}` (`route` array)
  - `RideService.endRide` -> `rides/{rideId}` (`active: false, endedAt`)
- **`.delete()`**:
  - `FirestoreService.deleteChannel` -> `channels/{id}` (non-recursive)
  - `FirestoreService.deleteGroup` -> `groups/{id}` (non-recursive)
- **Batch Writes**:
  - `FirestoreService.createChannel` -> `channels/{id}` + `channels/{id}/members/{ownerId}`
  - `FirestoreService.createGroup` -> `groups/{id}` + `groups/{id}/members/{ownerId}`
  - `ChatService.sendChannelMessage` -> `messages/{msgId}` + `channels/{id}` (`memberCount`/`messageCount` increment)
  - `ChatService.sendGroupMessage` -> `messages/{msgId}` + `groups/{id}` (`messageCount` increment)
  - `ChatService.sendPrivateMessage` -> `messages/{msgId}` + `conversations/{id}` (`lastMessage`, `unreadCounts`)
  - `ChatService.togglePinMessage` -> `messages/{msgId}` + `channels/{id}` (`pinnedMessageIds`)
- **Transactions**:
  - `FirestoreService.joinChannel` -> reads channel & member, writes member, increments `memberCount`
  - `FirestoreService.leaveChannel` -> reads channel & member, deletes member, decrements `memberCount`
  - `FirestoreService.joinGroup` -> reads group & member, writes member, increments `memberCount`
  - `FirestoreService.leaveGroup` -> reads group & member, deletes member, decrements `memberCount`
  - `RideService.join` -> reads `rides/{id}`, checks `active` & `maxMembers`, appends `uid` to `memberIds`

---

## 4. Required Composite Indexes (Missing `firestore.indexes.json`)

The following queries require composite indexes in Firestore:
1. `channels`: `visibility` (`ASC`) + `createdAt` (`DESC`)
2. `channels`: `ownerId` (`ASC`) + `createdAt` (`DESC`)
3. `groups`: `channelId` (`ASC`) + `createdAt` (`DESC`)
4. `conversations`: `participantIds` (`ARRAY_CONTAINS`) + `lastMessageAt` (`DESC`)
5. `rides`: `memberIds` (`ARRAY_CONTAINS`) + `createdAt` (`DESC`)
