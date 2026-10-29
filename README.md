# PubSub Chat — Production Setup & Running Guide

A real-time **Publisher–Subscriber Chat Application** built using **Flutter (Material 3)**, **Firebase Authentication**, **Cloud Firestore**, **Firebase Storage**, and **Firebase Cloud Messaging**.

---

## 📱 Features Implemented

1. **Authentication & User Management**
   - Email & password registration and login.
   - Distinct role selection: **Publisher** or **Subscriber**.
   - Unique username validation.
   - Profile management with dynamic avatars.
   - Password reset flow.

2. **Publisher Operations**
   - Create and manage communication channels.
   - Toggle subscriber messaging permissions (announcement-only vs. bidirectional).
   - Create and organize sub-groups under channels.
   - Pin important messages and announcements.
   - Dedicated **Publisher Dashboard** with live metrics (total channels, subscribers, and broadcast counts).

3. **Subscriber Operations**
   - Browse and explore public channels and sub-groups.
   - Join/leave channels and sub-groups freely.
   - Real-time messaging in authorized channels and groups.
   - Direct 1-on-1 private messaging with publishers.
   - Search subscribers by `@username`.

4. **Security & Data Integrity**
   - Production Firestore Security Rules (`firestore.rules`).
   - Role modification blocked at the security rule level.
   - Clean Architecture: Presentation, Providers (State Management), Services, and Data Models.

---

## 🚀 Running on Your Phone

### Step 1: Connect Your Phone
1. Enable **Developer Options** and **USB Debugging** on your Android phone.
2. Connect your phone to your PC via USB cable.
3. Accept the USB debugging prompt on your phone screen.

### Step 2: Connect to Your Firebase Project
Replace the demo keys in `lib/config/firebase_options.dart` with your real Firebase project credentials:
1. Run FlutterFire CLI in the project folder:
   ```bash
   flutterfire configure
   ```
   *Or download `google-services.json` from the Firebase Console and place it into `android/app/google-services.json`.*

2. Ensure **Email/Password Authentication**, **Firestore Database**, and **Storage** are enabled in your [Firebase Console](https://console.firebase.google.com/).

### Step 3: Run the Application
Run the command below in your terminal:
```bash
flutter run
```
If multiple devices are connected, select your phone by device ID:
```bash
flutter run -d <device-id>
```
To install a standalone debug APK onto your phone directly:
```bash
flutter build apk --debug
```
The APK will be generated at `build/app/outputs/flutter-apk/app-debug.apk`.
