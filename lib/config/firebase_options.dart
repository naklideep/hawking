import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not configured for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDemoKeyForPublisherSubscriberWeb00',
    appId: '1:100000000000:web:demoapp00000000000000',
    messagingSenderId: '100000000000',
    projectId: 'pubsub-chat-demo',
    authDomain: 'pubsub-chat-demo.firebaseapp.com',
    storageBucket: 'pubsub-chat-demo.appspot.com',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDemoKeyForPublisherSubscriberAndroid',
    appId: '1:100000000000:android:demoapp000000000000',
    messagingSenderId: '100000000000',
    projectId: 'pubsub-chat-demo',
    storageBucket: 'pubsub-chat-demo.appspot.com',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDemoKeyForPublisherSubscriberIOS0000',
    appId: '1:100000000000:ios:demoapp0000000000000000',
    messagingSenderId: '100000000000',
    projectId: 'pubsub-chat-demo',
    storageBucket: 'pubsub-chat-demo.appspot.com',
    iosBundleId: 'com.pubsub.pubsubChat',
  );
}
