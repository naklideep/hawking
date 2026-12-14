# Dependencies Audit — PubSub Chat

All direct dependencies from `pubspec.yaml` and their exact resolved versions from `pubspec.lock` (Dart SDK `^3.13.5`, Flutter `>=3.47.0`).

---

## 1. Direct Dependencies (`dependencies`)

| Package | `pubspec.yaml` Constraint | `pubspec.lock` Version | Where Used in `lib/` | Notes / Status |
| :--- | :--- | :--- | :--- | :--- |
| `flutter` | SDK | `0.0.0` | All UI files | Core SDK. |
| `cupertino_icons` | `^1.0.8` | `1.0.9` | Icon font asset | Standard Flutter dependency. |
| `firebase_core` | `^3.15.2` | `3.15.2` | `main.dart`, `firebase_options.dart`, `config/firebase_options.dart` | Firebase initialization. |
| `firebase_auth` | `^5.7.0` | `5.7.0` | `services/auth_service.dart`, `providers/auth_provider.dart` | Email/password auth & session stream. |
| `cloud_firestore` | `^5.6.12` | `5.6.12` | All `models/`, `auth_service.dart`, `firestore_service.dart`, `chat_service.dart`, `notification_service.dart`, `ride_service.dart`, `rides_screen.dart`, `ride_screen.dart` | Real-time DB; uses Android SQLite offline persistence by default. |
| `firebase_messaging` | `^15.2.4` | `15.2.10` | `services/notification_service.dart` | Token fetch & refresh only; no message handlers wired. |
| `firebase_storage` | `^12.4.10` | `12.4.10` | `auth_service.dart`, `firestore_service.dart`, `chat_service.dart` | Upload/delete methods exist; not triggered from any UI screen. |
| `provider` | `^6.1.5` | `6.1.5+1` | `main.dart`, `app_router.dart`, most screens | State management (`AuthProvider`, `ChannelProvider`). |
| `go_router` | `^15.1.2` | `15.1.3` | `main.dart`, `app_router.dart`, screens | Declarative routing & auth redirect. |
| `intl` | `^0.20.2` | `0.20.3` | *(Not directly imported)* | Declared in `pubspec.yaml`, unused directly in `lib/`. |
| `uuid` | `^4.5.1` | `4.6.0` | *(Not directly imported)* | Declared in `pubspec.yaml`, unused directly in `lib/`. |
| `cached_network_image` | `^3.4.1` | `3.4.1` | `widgets/custom_avatar.dart`, `widgets/message_bubble.dart` | Pulls in `flutter_cache_manager` and `sqflite` (`sqflite_android` 2.4.5). |
| `image_picker` | `^1.1.2` | `1.2.4` | *(Not directly imported)* | Declared in `pubspec.yaml`, completely unused in `lib/`. |
| `timeago` | `^3.7.0` | `3.7.1` | `utils/helpers.dart` | Formats relative timestamps. |
| `collection` | `^1.19.1` | `1.19.1` | *(Not directly imported)* | Declared directly in `pubspec.yaml`, unused directly in `lib/`. |
| `flutter_map` | `^8.4.0` | `8.4.0` | `screens/rides/create_ride_screen.dart`, `screens/rides/ride_screen.dart` | Interactive OpenStreetMap rendering & polylines/markers. |
| `latlong2` | `^0.10.1` | `0.10.1` | `services/ride_service.dart`, `create_ride_screen.dart`, `ride_screen.dart` | `LatLng` / `LatLngBounds` coordinate math. |
| `geolocator` | `^14.2.0` | `14.2.0` | `screens/rides/ride_screen.dart` | Live GPS position stream (`distanceFilter: 10`). |
| `share_plus` | `^13.3.1` | `13.3.1` | `screens/rides/ride_screen.dart` | OS share sheet for ride invite links. |
| `http` | `^1.7.0` | `1.7.0` | `services/ride_service.dart` | OSRM driving route HTTP GET calls. |

---

## 2. Dev Dependencies (`dev_dependencies`)

| Package | `pubspec.yaml` | `pubspec.lock` | Notes |
| :--- | :--- | :--- | :--- |
| `flutter_test` | SDK | `0.0.0` | Used in `test/widget_test.dart` (currently broken). |
| `flutter_lints` | `^6.0.0` | `6.1.0` | Referenced by `analysis_options.yaml`. |

---

## 3. Notable Transitive Dependencies (Relevant to Performance/SQLite Audit)
- `sqflite` (`2.4.5`) / `sqflite_android` (`2.4.5`) via `flutter_cache_manager` (`3.4.6`) -> `cached_network_image`.
- `flutter_plugin_android_lifecycle` (`2.0.35`), `geolocator_android` (`5.3.0`), `path_provider_android` (`2.3.1`), `image_picker_android` (`0.8.13+25`).
- `rxdart` (`0.28.0`), `proj4dart` (`3.0.1`), `dart_earcut` (`1.2.0`).
