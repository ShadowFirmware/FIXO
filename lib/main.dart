import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app/app.dart';
import 'firebase_options.dart';

Future<void> main() async {
  if (kReleaseMode) silenceConsole();
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const FixoApp());
}

/// En la versión de release no se escribe nada en la consola: ni mensajes de
/// depuración ni el detalle de los errores (rutas de archivos, datos o
/// pilas de llamadas). Los errores se siguen manejando en cada pantalla.
@visibleForTesting
void silenceConsole() {
  debugPrint = (String? message, {int? wrapWidth}) {};
  FlutterError.onError = (details) {};
  PlatformDispatcher.instance.onError = (error, stack) => true;
}
