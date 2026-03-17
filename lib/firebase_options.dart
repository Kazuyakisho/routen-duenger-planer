// File generated from google-services.json — duenger-planer-2026
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        // Windows / macOS / Linux / Web — use Android config as fallback
        return android;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyA2-jtkTbAMSg4xNFBHA24k2WR8FOsxEN4',
    appId: '1:609419898885:android:65cffaa50deff195302c6c',
    messagingSenderId: '609419898885',
    projectId: 'duenger-planer-2026',
    storageBucket: 'duenger-planer-2026.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyA2-jtkTbAMSg4xNFBHA24k2WR8FOsxEN4',
    appId: '1:609419898885:android:65cffaa50deff195302c6c',
    messagingSenderId: '609419898885',
    projectId: 'duenger-planer-2026',
    storageBucket: 'duenger-planer-2026.firebasestorage.app',
    iosBundleId: 'com.duengerplaner.duengerPlaner',
  );
}
