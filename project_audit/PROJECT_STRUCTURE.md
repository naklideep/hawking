# Project Structure — PubSub Chat (Flutter + Firebase)

This document maps the complete folder structure of `c:\Users\Lenovo\Documents\antigravity\elegant-hawking` (package `pubsub_chat`), excluding generated and cache directories (`build/`, `.dart_tool/`, `.git/`, `android/.gradle/`, `ios/Pods/`).

---

## 1. Root Directory

```text
elegant-hawking/
├── .idea/                              # JetBrains/Android Studio IDE metadata
├── android/                            # Android native wrapper & Gradle build config
├── ios/                                # iOS native wrapper & Xcode project
├── lib/                                # Primary Flutter/Dart application source (43 files)
├── test/                               # Automated Flutter tests (1 file)
├── web/                                # Flutter Web shell, manifest, and icons
├── .flutter-plugins-dependencies       # Generated plugin dependency map
├── .gitignore                          # Git ignore rules
├── .metadata                           # Flutter project metadata
├── analysis_options.yaml               # Dart/Flutter lint configuration (`flutter_lints`)
├── firebase.json                       # FlutterFire CLI platform config mapping
├── firestore.rules                     # Cloud Firestore security rules
├── project-structure.txt               # Snapshot file listing present in repo root
├── pubspec.lock                        # Exact resolved package versions
├── pubspec.yaml                        # Dart SDK, dependencies, and Flutter config
├── pubsub_chat.iml                     # IDE module file
└── README.md                           # Setup & running guide (partially outdated)
```

### Notable Missing Root / Config Files
- **`firestore.indexes.json`**: Not present in repository; required composite indexes are not defined in source control.
- **`storage.rules`**: Not present in repository; Firebase Storage rules are not version-controlled.
- **`functions/`**: No Firebase Cloud Functions directory exists despite `README.md` / `FirestoreService` comments referencing server-side recursive deletion or notifications.
- **`assets/`**: No image, font, or localization asset directories are configured in `pubspec.yaml` (only `uses-material-design: true`).

---

## 2. `lib/` Directory Tree

```text
lib/
├── main.dart                           # Application entry point, Firebase init, MultiProvider, GoRouter host
├── firebase_options.dart               # Active FlutterFire-generated FirebaseOptions (Android only)
│
├── config/
│   ├── constants.dart                  # `AppConstants` collection names, roles, statuses, pagination/validation limits
│   ├── firebase_options.dart           # UNUSED duplicate demo FirebaseOptions (contains placeholder project config)
│   └── theme.dart                      # `ThemeConfig` Material 3 light & dark themes
│
├── models/
│   ├── channel_model.dart              # `ChannelModel` (`channels` documents)
│   ├── conversation_model.dart         # `ConversationModel` (`conversations` documents)
│   ├── group_model.dart                # `GroupModel` (`groups` documents)
│   ├── join_request_model.dart         # `JoinRequestModel` (defined, currently unused in UI/services)
│   ├── member_model.dart               # `MemberModel` (`members` subcollection documents)
│   ├── message_model.dart              # `MessageModel` (channel/group/conversation `messages` subcollection)
│   ├── report_model.dart               # `ReportModel` (defined, currently unused in UI/services)
│   └── user_model.dart                 # `UserModel` (`users` documents)
│
├── providers/
│   ├── auth_provider.dart              # `AuthProvider` (`ChangeNotifier`) auth session, profile stream, FCM init
│   └── channel_provider.dart           # `ChannelProvider` (`ChangeNotifier`) channel & group operations/streams
│
├── router/
│   └── app_router.dart                 # `AppRouter` (`GoRouter`) routes, auth redirect, ride invite deep-link state
│
├── screens/
│   ├── auth/
│   │   ├── forgot_password_screen.dart # `ForgotPasswordScreen` password reset UI
│   │   ├── login_screen.dart           # `LoginScreen` email/password sign-in UI
│   │   └── register_screen.dart        # `RegisterScreen` sign-up with role selector (Subscriber/Publisher)
│   ├── channels/
│   │   ├── channel_detail_screen.dart  # `ChannelDetailScreen` channel feed, join/leave/delete, pin/delete messages
│   │   └── create_channel_screen.dart  # `CreateChannelScreen` form for creating a channel
│   ├── chat/
│   │   └── private_chat_screen.dart    # `PrivateChatScreen` 1-on-1 private messaging screen
│   ├── dashboard/
│   │   └── dashboard_screen.dart       # `DashboardScreen` publisher overview metrics and owned channels list
│   ├── groups/
│   │   ├── channel_groups_screen.dart  # `ChannelGroupsScreen` list of groups within a channel
│   │   ├── create_group_screen.dart    # `CreateGroupScreen` form for creating a sub-group
│   │   └── group_chat_screen.dart      # `GroupChatScreen` group messaging, join/leave/delete
│   ├── home/
│   │   ├── home_screen.dart            # `HomeScreen` bottom navigation shell & `_ChannelsTab`
│   │   └── search_screen.dart          # `SearchScreen` username prefix search -> opens private chat
│   ├── profile/
│   │   └── profile_screen.dart         # `ProfileScreen` profile display, displayName edit, sign-out
│   └── rides/
│       ├── create_ride_screen.dart     # `CreateRideScreen` interactive OSM map picker & ride creation
│       ├── ride_screen.dart            # `RideScreen` live GPS sharing, route map, ride chat, invite, end ride
│       └── rides_screen.dart           # `RidesScreen` user's rides list & join-by-code/link card
│
├── services/
│   ├── auth_service.dart               # `AuthService` Firebase Auth, user profile CRUD, Storage avatar upload
│   ├── chat_service.dart               # `ChatService` channel/group/private messaging, Storage image upload, pin/delete
│   ├── firestore_service.dart          # `FirestoreService` channel, group, membership transactions, user search
│   ├── notification_service.dart       # `NotificationService` FCM permission, token retrieval & persistence
│   └── ride_service.dart               # `RideService` OSRM HTTP routing, ride CRUD, join transaction, invite links
│
├── utils/
│   ├── helpers.dart                    # `Helpers` timeago formatting, initials, colors, conversation ID, snackbar/dialogs
│   └── validators.dart                 # `Validators` form input validation helpers
│
└── widgets/
    ├── custom_avatar.dart              # `CustomAvatar` `CachedNetworkImage` avatar with initials fallback
    ├── custom_button.dart              # `CustomButton` full-width Material 3 Elevated/Outlined loading button
    ├── custom_text_field.dart          # `CustomTextField` themed `TextFormField` wrapper
    └── message_bubble.dart             # `MessageBubble` chat message card (system, text, image, pinned, edited)
```

---

## 3. Native, Test, and Web Folders

### `android/`
- `android/settings.gradle.kts`: Gradle plugins (`dev.flutter.flutter-plugin-loader` 1.0.0, `com.android.application` 8.11.2, `com.google.gms.google-services` 4.3.15, `org.jetbrains.kotlin.android` 2.2.20).
- `android/build.gradle.kts`: Repositories (`google()`, `mavenCentral()`), custom `../../build` directory mapping.
- `android/gradle.properties`: JVM heap `-Xmx8G`, `android.useAndroidX=true`, `android.newDsl=false`, `android.builtInKotlin=false`.
- `android/gradle/wrapper/gradle-wrapper.properties`: Points to Gradle `8.14.3-all.zip`.
- `android/app/build.gradle.kts`: Application ID `com.pubsub.pubsub_chat`, Java 17 / JVM 17, applies `com.google.gms.google-services`.
- `android/app/google-services.json`: Firebase Android configuration matching `com.pubsub.pubsub_chat`.
- `android/app/src/main/AndroidManifest.xml`: Main activity entry (`MainActivity`), `android:label="pubsub_chat"`. **Lacks explicit `INTERNET`, location (`ACCESS_FINE_LOCATION`/`ACCESS_COARSE_LOCATION`), notification (`POST_NOTIFICATIONS`), and `pubsubride://` deep-link intent filters.**
- `android/app/src/debug/AndroidManifest.xml` & `android/app/src/profile/AndroidManifest.xml`: Declare `INTERNET` permission for debug/profile only.
- `android/app/src/main/kotlin/com/pubsub/pubsub_chat/MainActivity.kt`: Standard `FlutterActivity`.
- `android/app/src/main/res/`: Default Flutter launch background, launcher icons (`ic_launcher.png`), and light/night `styles.xml`.

### `ios/`
- `ios/Runner/Info.plist`: Standard iOS Runner configuration (`CFBundleDisplayName`: `Pubsub Chat`). No `GoogleService-Info.plist`, no `NSLocationWhenInUseUsageDescription`, and no custom URL scheme configured.
- `ios/Runner/AppDelegate.swift`, `SceneDelegate.swift`, `Main.storyboard`, `LaunchScreen.storyboard`, `Assets.xcassets/`.

### `web/`
- `web/index.html`, `web/manifest.json`, `web/favicon.png`, `web/icons/` (`Icon-192.png`, `Icon-512.png`, maskable icons). Standard Flutter web template (`pubsub_chat`).

### `test/`
- `test/widget_test.dart`: Unmodified default Flutter counter test referencing non-existent `MyApp()`.
