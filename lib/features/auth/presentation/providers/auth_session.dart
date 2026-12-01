import 'package:flutter/material.dart';

import '../../../../app/routes/route_names.dart';
import '../../../../core/errors/auth_failure.dart';
import '../../data/repositories/auth_repository_impl.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';

/// Sesión de la app: guarda el usuario autenticado para que cualquier
/// pantalla pueda consultarlo.
///
/// Firebase Authentication conserva la sesión en el dispositivo, así que al
/// abrir la app de nuevo [restore] recupera al usuario sin pedir credenciales.
class AuthSession extends ChangeNotifier {
  AuthSession._(this._repository);

  /// Crea una sesión independiente con otro repositorio, solo para pruebas.
  @visibleForTesting
  AuthSession.withRepository(AuthRepository repository) : this._(repository);

  static final AuthSession instance = AuthSession._(AuthRepositoryImpl());

  final AuthRepository _repository;

  AppUser? _currentUser;

  AppUser? get currentUser => _currentUser;
  bool get isAuthenticated => _currentUser != null;

  void start(AppUser user) {
    _currentUser = user;
    notifyListeners();
  }

  /// Reemplaza los datos del usuario en sesión después de modificarlos, para
  /// que las pantallas que escuchan la sesión muestren la información nueva.
  void update(AppUser user) {
    if (user.uid != _currentUser?.uid) return;
    _currentUser = user;
    notifyListeners();
  }

  /// Devuelve el usuario de la sesión guardada, o `null` si hay que iniciar
  /// sesión de nuevo.
  Future<AppUser?> restore() async {
    _currentUser = await _repository.restoreSession();
    notifyListeners();
    return _currentUser;
  }

  Future<void> signOut() async {
    await _repository.signOut();
    _currentUser = null;
    _endedMessage = null;
    notifyListeners();
  }

  // Correo confirmado con la sesión abierta (HU-2.2, HU-3.2, HU-4.2 y
  // HU-4.5).

  bool _syncing = false;

  String? _endedMessage;

  /// Por qué se cerró la sesión sin que el usuario lo pidiera, para avisarle
  /// en el inicio de sesión. Se borra con [clearEndedMessage].
  String? get endedMessage => _endedMessage;

  void clearEndedMessage() => _endedMessage = null;

  /// Si el usuario ya abrió el enlace de su correo nuevo, lo aplica en su
  /// perfil sin cerrar la sesión: las pantallas que escuchan la sesión
  /// muestran el correo nuevo. Se llama al volver a la app y al abrir el
  /// perfil.
  ///
  /// Si Firebase ya cerró la sesión por el cambio, se termina aquí también y
  /// el motivo queda en [endedMessage].
  Future<void> syncConfirmedEmail() async {
    final user = _currentUser;
    if (user == null || _syncing) return;
    _syncing = true;
    try {
      final updated = await _repository.syncConfirmedEmail(user.uid);
      if (updated == null || _currentUser?.uid != user.uid) return;
      _currentUser = updated;
      notifyListeners();
    } on AuthFailure catch (failure) {
      if (_currentUser?.uid != user.uid) return;
      _currentUser = null;
      _endedMessage = failure.message;
      notifyListeners();
    } catch (_) {
      // Se vuelve a revisar la próxima vez.
    } finally {
      _syncing = false;
    }
  }
}

/// Cierra la sesión y regresa al login sin dejar pantallas atrás.
Future<void> signOutAndGoToLogin(BuildContext context) async {
  await AuthSession.instance.signOut();
  if (!context.mounted) return;
  Navigator.pushNamedAndRemoveUntil(context, RouteNames.login, (_) => false);
}
