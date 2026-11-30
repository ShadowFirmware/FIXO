import 'dart:async';

import 'package:firebase_core/firebase_core.dart';

/// Tiempo máximo para que lleguen los datos de una consulta.
const loadTimeout = Duration(seconds: 15);

/// Tiempo máximo para guardar algo o terminar una operación.
const saveTimeout = Duration(seconds: 20);

/// Error que se lanza cuando una operación tarda demasiado. Usa el mismo
/// código que Firebase (`deadline-exceeded`), así cada repositorio lo
/// traduce con el mismo mensaje que la falta de conexión: con una red muy
/// lenta la app no se queda cargando sin avisar.
FirebaseException get slowConnection => FirebaseException(
  plugin: 'fixo',
  code: 'deadline-exceeded',
  message: 'La operación tardó demasiado.',
);

extension FutureTimeout<T> on Future<T> {
  /// Falla con [slowConnection] si no termina en [limit].
  Future<T> orTimeout([Duration limit = saveTimeout]) =>
      timeout(limit, onTimeout: () => throw slowConnection);
}

extension StreamTimeout<T> on Stream<T> {
  /// Emite [slowConnection] si el primer dato no llega en [limit]. Sigue
  /// escuchando: si después llegan los datos, se emiten normalmente y la
  /// pantalla sale del error sola.
  Stream<T> orTimeout([Duration limit = loadTimeout]) {
    late final StreamController<T> controller;
    StreamSubscription<T>? subscription;
    Timer? timer;

    controller = StreamController<T>(
      onListen: () {
        timer = Timer(limit, () => controller.addError(slowConnection));
        subscription = listen(
          (data) {
            timer?.cancel();
            controller.add(data);
          },
          onError: (Object error, StackTrace stack) {
            timer?.cancel();
            controller.addError(error, stack);
          },
          onDone: () {
            timer?.cancel();
            controller.close();
          },
        );
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () async {
        timer?.cancel();
        await subscription?.cancel();
      },
    );
    return controller.stream;
  }
}
