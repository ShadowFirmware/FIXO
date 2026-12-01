import '../config/app_environment.dart';

/// Cuenta de Cloudinary donde se guardan las fotos y videos de evidencia.
///
/// El proyecto usa el plan Spark de Firebase, que no incluye Storage, así
/// que las evidencias se suben a Cloudinary y en Firestore solo se guarda
/// su URL.
///
/// Para configurarlo, en el panel de Cloudinary:
/// 1. Copia el *Cloud name* del Dashboard en [cloudName].
/// 2. En Settings → Upload → Upload presets, crea un preset con
///    *Signing mode: Unsigned* y pon su nombre en [uploadPreset].
abstract final class CloudinaryConfig {
  static const String cloudName = 'a60rrjpn';
  static const String uploadPreset = 'n752cjos';

  /// Carpeta raíz de las evidencias dentro de la cuenta. Cada ambiente usa
  /// la suya para que las pruebas no se mezclen con las evidencias reales.
  static String get folder => folderFor(AppEnvironment.current);

  static String folderFor(AppEnvironment environment) => switch (environment) {
    AppEnvironment.dev => 'fixo',
    AppEnvironment.prod => 'fixo-prod',
  };
}
