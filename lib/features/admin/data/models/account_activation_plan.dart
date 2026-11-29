import '../../../auth/domain/entities/app_user.dart';
import '../../../notifications/data/models/notification_notices.dart';

/// Reglas para que el administrador vuelva a habilitar una cuenta desde
/// Usuarios (HU-4.6 y HU-7.4). Son funciones puras para poder probarlas sin
/// Firestore.
abstract final class AccountActivationPlan {
  /// Cambios en el perfil: la cuenta vuelve a estar activa y, si es un
  /// técnico, disponible para nuevas asignaciones.
  static Map<String, dynamic> update({required bool technician}) => {
    'estadoCuenta': AccountStatus.active.value,
    if (technician) 'disponible': true,
  };

  /// Aviso de reactivación para el usuario [uid], solo si su cuenta estaba
  /// deshabilitada de forma indefinida por sus reportes de conducta (HU-6.1
  /// y HU-7.4). Habilitar una cuenta dada de baja no lo envía. `null` si no
  /// corresponde.
  static Map<String, dynamic>? notice({
    required String uid,
    required Map<String, dynamic>? user,
  }) => user?['estadoCuenta'] == AccountStatus.disabled.value
      ? NotificationNotices.accountReactivated(userId: uid, byAdmin: true)
      : null;
}
