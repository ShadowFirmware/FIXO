import '../entities/app_user.dart';

abstract interface class AuthRepository {
  /// Valida las credenciales y devuelve el perfil del usuario.
  ///
  /// Lanza [AuthFailure] si las credenciales no son válidas, el usuario no
  /// está registrado en el sistema o su cuenta no tiene acceso.
  Future<AppUser> signIn({required String email, required String password});

  /// Devuelve el usuario de la sesión guardada, o `null` si no hay sesión o
  /// la cuenta ya no tiene acceso.
  Future<AppUser?> restoreSession();

  /// Si el usuario [uid] confirmó su correo nuevo con la sesión abierta, lo
  /// aplica en su perfil y devuelve el perfil actualizado. Devuelve `null`
  /// si no hay un cambio de correo confirmado o no se pudo revisar.
  ///
  /// Lanza [AuthFailure] y cierra la sesión si Firebase ya la invalidó por
  /// el cambio de correo.
  Future<AppUser?> syncConfirmedEmail(String uid);

  Future<void> signOut();
}
