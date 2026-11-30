import 'package:firebase_auth/firebase_auth.dart';

import '../../../../core/utils/timeouts.dart';
import '../../../../core/errors/auth_failure.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_data_source.dart';
import '../models/user_model.dart';

class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl({AuthRemoteDataSource? remote})
    : _remote = remote ?? AuthRemoteDataSource();

  final AuthRemoteDataSource _remote;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final uid = await _remote
          .signIn(email: email, password: password)
          .orTimeout();
      return await _loadProfile(uid);
    } on FirebaseAuthException catch (e) {
      throw _mapAuthException(e);
    } on FirebaseException catch (e) {
      throw const {'unavailable', 'deadline-exceeded'}.contains(e.code)
          ? AuthFailure.network
          : AuthFailure.unknown;
    }
  }

  @override
  Future<AppUser?> restoreSession() async {
    final uid = _remote.currentUid;
    if (uid == null) return null;
    try {
      // La sesión guardada puede tener el correo anterior: se vuelve a leer
      // para aplicar el correo que se confirmó mientras la app estaba
      // cerrada.
      await _remote.reloadCurrentEmail().orTimeout();
    } on FirebaseAuthException catch (e) {
      if (_sessionEnded(e)) {
        await _remote.signOut().orTimeout();
        return null;
      }
      // Sin conexión se entra con lo que ya se tiene.
    } on Exception {
      // Igual que sin conexión.
    }
    try {
      return await _loadProfile(uid);
    } on Exception {
      return null;
    }
  }

  @override
  Future<AppUser?> syncConfirmedEmail(String uid) async {
    final UserModel? user;
    try {
      user = await _remote.fetchUser(uid).orTimeout();
    } on Exception {
      return null;
    }
    final pending = user?.pendingEmail;
    if (user == null || pending == null) return null;

    final String? email;
    try {
      email = await _remote.reloadCurrentEmail().orTimeout();
    } on FirebaseAuthException catch (e) {
      if (!_sessionEnded(e)) return null;
      // Firebase invalida la sesión al confirmarse el correo nuevo: se cierra
      // y se pide entrar con ese correo.
      await _remote.signOut().orTimeout();
      throw AuthFailure.emailChanged(pending);
    } on Exception {
      return null;
    }
    if (email?.toLowerCase() != pending) return null;

    try {
      await _remote.confirmEmail(uid, pending).orTimeout();
    } on Exception {
      // Se vuelve a intentar en la siguiente revisión o al iniciar sesión.
      return null;
    }
    return user.copyWithEmail(pending);
  }

  /// Códigos con los que Firebase indica que la sesión ya no es válida, por
  /// ejemplo después de confirmar un cambio de correo.
  static bool _sessionEnded(FirebaseAuthException e) => const {
    'user-token-expired',
    'invalid-user-token',
    'user-not-found',
    'user-disabled',
  }.contains(e.code);

  @override
  Future<void> signOut() => _remote.signOut().orTimeout();

  /// Cierra la sesión de Firebase si la cuenta existe en Authentication pero
  /// no tiene un perfil válido en `usuarios` o no tiene acceso.
  Future<AppUser> _loadProfile(String uid) async {
    try {
      final user = await _remote.fetchUser(uid).orTimeout();
      if (user == null) throw AuthFailure.notRegistered;
      _ensureCanAccess(user);
      return await _applyConfirmedEmail(await _reactivateIfExpired(user));
    } on FormatException {
      await _remote.signOut().orTimeout();
      throw AuthFailure.notRegistered;
    } on AuthFailure {
      await _remote.signOut().orTimeout();
      rethrow;
    } on FirebaseException {
      await _remote.signOut().orTimeout();
      rethrow;
    }
  }

  /// Si Authentication ya tiene el correo pendiente, el enlace se confirmó y
  /// el perfil pasa a usarlo. Solo se compara con el correo pendiente para no
  /// deshacer los cambios de correo hechos por un administrador.
  Future<AppUser> _applyConfirmedEmail(UserModel user) async {
    final pending = user.pendingEmail;
    if (pending == null) return user;
    if (pending != _remote.currentEmail?.toLowerCase()) {
      // El administrador cambió el correo (HU-4.5): como la app no puede
      // cambiar el correo de acceso de otra persona, se le envía el enlace
      // ahora que inició sesión. Si falla, se intenta en el siguiente inicio.
      if (!user.pendingEmailLinkSent) {
        try {
          await _remote.sendEmailChangeLink(user.uid, pending).orTimeout();
        } on Exception {
          return user;
        }
        return user.withPendingLinkSent();
      }
      return user;
    }
    await _remote.confirmEmail(user.uid, pending).orTimeout();
    return user.copyWithEmail(pending);
  }

  /// Si [user] entra porque su suspensión temporal ya terminó, su cuenta
  /// vuelve a quedar activa y recibe el aviso (HU-6.1). Si falla, entra
  /// igual y se intenta en el siguiente inicio de sesión.
  Future<UserModel> _reactivateIfExpired(UserModel user) async {
    if (user.accountStatus != AccountStatus.suspended) return user;
    try {
      if (!await _remote.reactivateExpiredSuspension(user.uid).orTimeout()) {
        return user;
      }
      return await _remote.fetchUser(user.uid).orTimeout() ?? user;
    } on Exception {
      return user;
    }
  }

  /// Una suspensión temporal cuyo plazo ya terminó no bloquea el acceso
  /// (HU-7.4).
  void _ensureCanAccess(AppUser user) {
    switch (user.accountStatus) {
      case AccountStatus.active:
        return;
      case AccountStatus.removed:
        throw AuthFailure.accountRemoved;
      case AccountStatus.disabled:
        throw AuthFailure.accountDisabled;
      case AccountStatus.suspended:
        final until = user.suspendedUntil;
        if (until != null && DateTime.now().isAfter(until)) return;
        throw AuthFailure.accountSuspended(until);
    }
  }

  AuthFailure _mapAuthException(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'invalid-email':
      case 'wrong-password':
      case 'user-not-found':
      case 'user-disabled':
        return AuthFailure.invalidCredentials;
      case 'too-many-requests':
        return AuthFailure.tooManyRequests;
      case 'network-request-failed':
        return AuthFailure.network;
      default:
        return AuthFailure.unknown;
    }
  }
}
