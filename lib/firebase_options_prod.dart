// Configuración de Firebase generada con `firebase apps:sdkconfig`.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// [FirebaseOptions] del ambiente de producción (proyecto `fixo-prod-2026`).
///
/// La app no lo usa directamente: `DefaultFirebaseOptions` elige este o el
/// de desarrollo según el ambiente.
class ProdFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.windows:
        return windows;
      default:
        throw UnsupportedError(
          'Producción no está configurada para esta plataforma.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyA6PWOwafrn15uHKNav6oAPGGlNVb3aYFM',
    appId: '1:778308904574:android:360ed24ce9b7c0af935a2f',
    messagingSenderId: '778308904574',
    projectId: 'fixo-prod-2026',
    storageBucket: 'fixo-prod-2026.firebasestorage.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCQ6BOd07iOoHs67tnUHacVLsrINL9RxrA',
    appId: '1:778308904574:web:904db86d5267ff88935a2f',
    messagingSenderId: '778308904574',
    projectId: 'fixo-prod-2026',
    authDomain: 'fixo-prod-2026.firebaseapp.com',
    storageBucket: 'fixo-prod-2026.firebasestorage.app',
  );

  static const FirebaseOptions windows = web;
}
