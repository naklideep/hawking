# Security Audit — PubSub Chat

This audit evaluates `firestore.rules`, client-side authorization/validation, and Android/iOS platform security configurations. **No security rules or application files were modified during this audit.**

---

## 1. Critical Findings in `firestore.rules`

### 1.1 Missing Rules for `rides`, `rides/{rideId}/locations`, and `rides/{rideId}/messages` (CRITICAL)
- **Location**: `firestore.rules` (entire file).
- **Finding**: There are zero `match` blocks for `rides` or its `locations` and `messages` subcollections.
- **Impact**:
  - Under the repository's `firestore.rules`, **every ride read, creation, join, GPS update, and ride chat write is denied** by Firestore's default-deny rule.
  - Conversely, if permissive fallback/test-mode rules were deployed in Firebase Console (unverifiable from local code), all ride data and **real-time user GPS coordinates (`locations`)** would be exposed to unauthorized users.

### 1.2 Private Channels & Groups Are Readable by Any Authenticated User (HIGH)
- **Location**: `firestore.rules` lines 37, 44, 52, 63, 70, 77.
- **Finding**:
  - `channels/{channelId}`, `channels/{channelId}/members/{memberId}`, `channels/{channelId}/messages/{messageId}` all use `allow read: if isAuthenticated();`.
  - `groups/{groupId}`, `groups/{groupId}/members/{memberId}`, `groups/{groupId}/messages/{messageId}` all use `allow read: if isAuthenticated();`.
- **Impact**: Any signed-in user can read **private** channels, **private** groups, private member lists, and all messages inside them directly via the Firestore SDK without being a member.

### 1.3 Broken / Unauthorized Channel & Group Message Creation Rules (HIGH)
- **Location**: `firestore.rules` lines 53, 78.
- **Finding**: `allow create: if isAuthenticated() && request.resource.data.senderId == request.auth.uid;`
- **Impact**:
  - Does **not** verify channel/group membership (`exists(.../members/$(request.auth.uid))`).
  - Does **not** enforce `subscriberMessagingEnabled` (channels) or `memberMessagingEnabled` (groups). Any authenticated non-member can inject messages into announcement-only or private channels/groups.
  - **Paradoxically**, because `ChatService.sendChannelMessage` and `sendGroupMessage` run a batch update on the parent channel/group (`messageCount` increment) and lines 39/65 restrict parent updates to `ownerId == request.auth.uid`, legitimate subscribers are **blocked** from sending messages under `firestore.rules`!

### 1.4 Broken Parent-Document Updates During Join/Leave vs. Self-Elevation in `members` (HIGH)
- **Location**: `firestore.rules` lines 39, 46, 65, 71.
- **Finding**:
  - `allow create, update` on `members/{memberId}` lets `request.auth.uid == memberId` create/update their own membership on **any** channel or group (even `private` ones) and set arbitrary `role: 'admin'` or `status: 'active'`.
  - Simultaneously, `FirestoreService.joinChannel`, `leaveChannel`, `joinGroup`, and `leaveGroup` atomically update `memberCount` on the parent `channels/{id}` / `groups/{id}` document, which fails `resource.data.ownerId == request.auth.uid` (lines 39, 65) for every non-owner user.

### 1.5 Non-Participants Can Write to Private 1-on-1 Conversations (CRITICAL)
- **Location**: `firestore.rules` lines 92–95 (`conversations/{conversationId}/messages/{messageId}`).
- **Finding**:
  ```text
  allow read: if isAuthenticated() && request.auth.uid in get(.../conversations/$(conversationId)).data.participantIds;
  allow create: if isAuthenticated() && request.resource.data.senderId == request.auth.uid;
  ```
- **Impact**: `create` does **not** check whether `request.auth.uid` is in `participantIds` of the parent conversation! Any authenticated user who guesses or computes a `conversationId` (`uid1_uid2`) can write messages into someone else's private chat.

### 1.6 Client-Controlled Publisher Role Assignment (HIGH)
- **Location**: `firestore.rules` line 27 & `lib/services/auth_service.dart` lines 65–72.
- **Finding**: `allow create` permits any user to register directly with `role: 'publisher'` (`accountStatus: 'active'`). No Cloud Function or admin approval workflow enforces privileged role assignment.

### 1.7 Broad PII Read Access on `users` and `joinRequests` (MEDIUM)
- **Location**: `firestore.rules` lines 24, 100.
- **Finding**: `allow read: if isAuthenticated();` on `users/{userId}` and `joinRequests/{requestId}`.
- **Impact**: Exposes all users' `email`, `fcmToken`, `accountStatus`, and join request emails to any authenticated account.

### 1.8 Cross-Publisher `joinRequests` Manipulation (MEDIUM)
- **Location**: `firestore.rules` line 102.
- **Finding**: `allow update: if isPublisher();`
- **Impact**: Any user with `role == 'publisher'` can approve or reject join requests belonging to **another** publisher's channels or groups.

### 1.9 Missing Field & Timestamp Validation in Rules (MEDIUM)
- `createdAt == request.time` is not enforced for messages/channels/groups.
- `ownerId` immutability is not checked on `channels`/`groups` updates (`request.resource.data.ownerId == resource.data.ownerId`).
- `users/{userId}` `create` does not enforce `uid == userId` or `accountStatus == 'active'`.

---

## 2. Client & Platform Security Observations

- **No hardcoded admin secrets**: Confirmed no Firebase Admin SDK credentials or service-account JSONs exist in the client repo. (`firebase_options.dart` and `google-services.json` contain standard public Firebase client config.)
- **Unused demo config**: `lib/config/firebase_options.dart` contains placeholder keys and should be removed to avoid confusion.
- **Missing Android permissions in `android/app/src/main/AndroidManifest.xml`**: Release builds lack `INTERNET`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, and `POST_NOTIFICATIONS`.
- **Unvalidated input in `ProfileScreen`**: `ProfileScreen` attaches `Validators.validateDisplayName` without a `Form` widget, allowing empty or oversized display names to be submitted.

---

## 3. Recommended Security Fixes (Summary)
1. Add strict `rides`, `rides/{rideId}/locations`, and `rides/{rideId}/messages` rules verifying `request.auth.uid in ride.data.memberIds`, `userId == request.auth.uid` on location writes, and `active == true` checks.
2. Fix `conversations/{id}/messages` `create` rule to require `request.auth.uid in get(...).data.participantIds`.
3. Enforce channel/group `visibility == 'public'` and membership checks on reads; enforce `subscriberMessagingEnabled` / `memberMessagingEnabled` and active membership on message creation.
4. Move `memberCount` / `messageCount` increments (or channel/group recursive deletion and publisher role approval) to Cloud Functions, OR allow strictly validated `+1`/`-1` `memberCount` transitions on join/leave while locking down `members/{memberId}` fields.
5. Restrict `joinRequests` read/update to the target channel/group owner and requester.
6. Enforce `createdAt == request.time` and immutable `ownerId` / `uid` fields in `firestore.rules`.
