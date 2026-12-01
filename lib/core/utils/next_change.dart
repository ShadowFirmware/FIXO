import 'dart:async';

import 'package:flutter/foundation.dart';

/// Se completa la próxima vez que [notifier] avisa un cambio, o al pasar
/// [timeout]. Sirve para que el indicador de "deslizar para recargar" siga
/// girando hasta que lleguen los datos nuevos (o el error), sin ocultar los
/// que ya se muestran.
Future<void> nextChange(
  Listenable notifier, {
  Duration timeout = const Duration(seconds: 10),
}) {
  final completer = Completer<void>();
  void listener() {
    if (!completer.isCompleted) completer.complete();
  }

  notifier.addListener(listener);
  return completer.future
      .timeout(timeout, onTimeout: () {})
      .whenComplete(() => notifier.removeListener(listener));
}
