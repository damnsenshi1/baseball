// File generated from the user's FlutterFire configuration.
// ignore_for_file: type=lint

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for iOS.',
        );
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for macOS.',
        );
      case TargetPlatform.windows:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for Windows.',
        );
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for Linux.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDSgOUl-S1NPrmrNPj8h8Y6YC8ir-VlZzM',
    appId: '1:922167855840:web:767303118b20b11ba4de85',
    messagingSenderId: '922167855840',
    projectId: 'baseball-af805',
    authDomain: 'baseball-af805.firebaseapp.com',
    storageBucket: 'baseball-af805.firebasestorage.app',
    measurementId: 'G-JB4LPMG1B4',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAnPPhsge2GoygYP6WDExgN-mTeqZQZins',
    appId: '1:922167855840:android:805a960aefc72a46a4de85',
    messagingSenderId: '922167855840',
    projectId: 'baseball-af805',
    storageBucket: 'baseball-af805.firebasestorage.app',
  );
}
