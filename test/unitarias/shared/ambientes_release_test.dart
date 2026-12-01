import 'package:fixo/core/config/app_environment.dart';
import 'package:fixo/core/constants/cloudinary_config.dart';
import 'package:fixo/firebase_options.dart';
import 'package:fixo/firebase_options_dev.dart';
import 'package:fixo/firebase_options_prod.dart';
import 'package:fixo/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ambientes de desarrollo y producción, y versión de release sin nada en la
/// consola (ver docs/ambientes-y-release.md).
void main() {
  test('PU-776 el ambiente sale de --dart-define=FIXO_ENV y por omisión es '
      'desarrollo', () {
    expect(AppEnvironment.resolve('prod'), AppEnvironment.prod);
    expect(AppEnvironment.resolve('dev'), AppEnvironment.dev);
    expect(AppEnvironment.resolve(null), AppEnvironment.dev);
    expect(AppEnvironment.resolve(''), AppEnvironment.dev);
    // Solo "prod" exacto es producción, igual que en Gradle: un valor mal
    // escrito nunca lleva a producción.
    expect(AppEnvironment.resolve('PROD'), AppEnvironment.dev);
    expect(AppEnvironment.resolve(' prod'), AppEnvironment.dev);
    expect(AppEnvironment.resolve('staging'), AppEnvironment.dev);

    // Las pruebas corren sin FIXO_ENV.
    expect(AppEnvironment.current, AppEnvironment.dev);
    expect(AppEnvironment.prod.isProduction, isTrue);
    expect(AppEnvironment.dev.isProduction, isFalse);
  });

  test('PU-777 cada ambiente usa su proyecto de Firebase y su carpeta de '
      'Cloudinary', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final dev = DefaultFirebaseOptions.forEnvironment(AppEnvironment.dev);
    final prod = DefaultFirebaseOptions.forEnvironment(AppEnvironment.prod);
    expect(dev.projectId, 'fixo-a7763');
    expect(prod.projectId, 'fixo-prod-2026');
    expect(dev, DevFirebaseOptions.android);
    expect(prod, ProdFirebaseOptions.android);
    expect(dev.apiKey, isNot(prod.apiKey));
    expect(DefaultFirebaseOptions.currentPlatform.projectId, 'fixo-a7763');

    expect(CloudinaryConfig.folderFor(AppEnvironment.dev), 'fixo');
    expect(CloudinaryConfig.folderFor(AppEnvironment.prod), 'fixo-prod');
    expect(CloudinaryConfig.folder, 'fixo');
  });

  test('PU-778 en release no se escribe nada en la consola', () {
    final originalPrint = debugPrint;
    final originalOnError = FlutterError.onError;
    final originalPlatformError = PlatformDispatcher.instance.onError;
    addTearDown(() {
      debugPrint = originalPrint;
      FlutterError.onError = originalOnError;
      PlatformDispatcher.instance.onError = originalPlatformError;
    });

    final printed = <String?>[];
    debugPrint = (message, {wrapWidth}) => printed.add(message);
    silenceConsole();

    debugPrint('dato privado');
    FlutterError.onError!(
      FlutterErrorDetails(exception: StateError('ruta/del/archivo.dart')),
    );
    final handled = PlatformDispatcher.instance.onError!(
      StateError('error sin atrapar'),
      StackTrace.current,
    );

    expect(printed, isEmpty);
    // El error queda atendido: no llega a la consola del sistema.
    expect(handled, isTrue);
  });
}
