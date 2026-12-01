import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

import 'core/config/app_environment.dart';
import 'firebase_options_dev.dart';
import 'firebase_options_prod.dart';

/// [FirebaseOptions] del ambiente actual ([AppEnvironment.current]):
/// desarrollo usa `fixo-a7763` y producción `fixo-prod-2026`.
///
/// ```dart
/// await Firebase.initializeApp(
///   options: DefaultFirebaseOptions.currentPlatform,
/// );
/// ```
abstract final class DefaultFirebaseOptions {
  // Con una condición constante, el compilador deja en el binario solo la
  // configuración del ambiente que se compila.
  static FirebaseOptions get currentPlatform => AppEnvironment.isProductionBuild
      ? ProdFirebaseOptions.currentPlatform
      : DevFirebaseOptions.currentPlatform;

  static FirebaseOptions forEnvironment(AppEnvironment environment) =>
      switch (environment) {
        AppEnvironment.dev => DevFirebaseOptions.currentPlatform,
        AppEnvironment.prod => ProdFirebaseOptions.currentPlatform,
      };
}
