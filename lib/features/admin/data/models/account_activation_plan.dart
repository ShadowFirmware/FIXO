import '../../../auth/domain/entities/app_user.dart';
import '../../../notifications/data/models/notification_notices.dart';

/// Cómo queda la vivienda de un residente que se vuelve a habilitar.
enum HousingRelink {
  /// Sigue registrado en ella.
  keep,

  /// Está libre: se registra otra vez.
  assign,

  /// Ya no puede recuperarla.
  release,
}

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

  /// Qué hacer con la vivienda del residente [uid] al habilitarlo: la baja
  /// lo quitó de ella (`residenteActivoId`), así que hay que volver a
  /// ponerlo. Si mientras tanto la vivienda se asignó a otra persona o ya no
  /// está activa, el residente queda sin vivienda.
  static HousingRelink relink({
    required String uid,
    required Map<String, dynamic>? housing,
  }) {
    final current = housing?['residenteActivoId'];
    if (current == uid) return HousingRelink.keep;
    if (housing == null || current != null || housing['activa'] != true) {
      return HousingRelink.release;
    }
    return HousingRelink.assign;
  }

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
