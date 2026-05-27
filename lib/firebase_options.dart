import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not configured for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBKvbC_ovYn_eVedk-QANmoUB33p-l08q4',
    appId: '1:1057731349483:android:bcf1d8401e80a428cd67ae',
    messagingSenderId: '1057731349483',
    projectId: 'appmess-7eae8',
    authDomain: 'appmess-7eae8.firebaseapp.com',
    storageBucket: 'appmess-7eae8.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBKvbC_ovYn_eVedk-QANmoUB33p-l08q4',
    appId: '1:1057731349483:android:bcf1d8401e80a428cd67ae',
    messagingSenderId: '1057731349483',
    projectId: 'appmess-7eae8',
    storageBucket: 'appmess-7eae8.firebasestorage.app',
  );
}
