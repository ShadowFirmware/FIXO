/// Ambiente en el que corre la app.
///
/// | Ambiente | Firebase | App de Android | Carpeta de Cloudinary |
/// |---|---|---|---|
/// | [dev] | `fixo-a7763` | "FIXO Dev" (`com.example.fixo.dev`) | `fixo` |
/// | [prod] | `fixo-prod-2026` | "FIXO" (`com.example.fixo`) | `fixo-prod` |
///
/// Se elige al ejecutar o compilar, igual en Android y en la web:
///
/// ```bash
/// flutter run                              # desarrollo
/// flutter run --dart-define=FIXO_ENV=prod  # producción
/// ```
///
/// Android lee el mismo valor en `android/app/build.gradle.kts` para elegir
/// el nombre, el paquete y el proyecto de Firebase. Sin `FIXO_ENV`, o con un
/// valor desconocido, se usa [dev], para que nadie escriba en producción por
/// accidente.
enum AppEnvironment {
  dev('dev', 'Desarrollo'),
  prod('prod', 'Producción');

  const AppEnvironment(this.value, this.label);

  final String value;
  final String label;

  bool get isProduction => this == prod;

  /// Valor de `--dart-define=FIXO_ENV=...`.
  static const _define = String.fromEnvironment('FIXO_ENV');

  /// `true` si esta compilación es de producción. Es una constante para que
  /// el compilador quite del binario la configuración del otro ambiente.
  static const bool isProductionBuild = _define == 'prod';

  /// Ambiente de esta compilación.
  static const AppEnvironment current = isProductionBuild ? prod : dev;

  /// Ambiente para el valor [define] de `FIXO_ENV`, igual que en Gradle:
  /// solo `prod` exacto es producción; cualquier otro valor usa [dev].
  static AppEnvironment resolve(String? define) =>
      define == prod.value ? prod : dev;
}
