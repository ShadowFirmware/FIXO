import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../../core/constants/firestore_collections.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/domain/entities/app_user.dart';
import '../../../housing/data/models/housing_model.dart';
import '../../../incidents/data/models/incident_model.dart';
import '../../../incidents/domain/entities/incident.dart';
import '../../../notifications/data/datasources/notification_remote_data_source.dart';
import '../../../notifications/data/models/notification_model.dart';
import '../../../notifications/data/models/notification_notices.dart';
import '../../../notifications/domain/entities/app_notification.dart';
import '../../../notifications/domain/entities/notification_recipients.dart';
import '../models/assignment_plan.dart';
import '../models/conduct_sanction_plan.dart';
import '../models/rejection_plan.dart';

/// La incidencia ya no está pendiente (otro administrador la atendió).
class IncidentNotPendingException implements Exception {
  const IncidentNotPendingException();
}

/// La incidencia fue rechazada: es definitiva y ya no se puede asignar.
class IncidentRejectedException implements Exception {
  const IncidentRejectedException();
}

/// El técnico dejó de estar disponible o activo antes de confirmar.
class TechnicianUnavailableException implements Exception {
  const TechnicianUnavailableException();
}

/// Acceso a Firestore para la gestión de incidencias del administrador
/// (HU-4.8, las acciones de asignar y rechazar, y el historial HU-4.11).
class IncidentAdminRemoteDataSource {
  IncidentAdminRemoteDataSource({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _incidents =>
      _firestore.collection(FirestoreCollections.incidents);

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection(FirestoreCollections.users);

  CollectionReference<Map<String, dynamic>> get _housings =>
      _firestore.collection(FirestoreCollections.housings);

  CollectionReference<Map<String, dynamic>> get _notifications =>
      _firestore.collection(FirestoreCollections.notifications);

  NotificationRemoteDataSource get _notifier =>
      NotificationRemoteDataSource(firestore: _firestoreOverride);

  static final assignedType = NotificationType.incidentAssigned.value;
  static final rejectedType = NotificationType.incidentRejected.value;

  /// Escucha las incidencias en estado "Pendiente". Se ordenan en la app
  /// para no necesitar un índice compuesto en Firestore.
  Stream<List<IncidentModel>> watchPending() {
    return _incidents
        .where('estado', isEqualTo: IncidentStatus.pending.value)
        .snapshots()
        .map((query) => [for (final doc in query.docs) ?_tryParse(doc)]);
  }

  /// Escucha todas las incidencias, sin importar su estado (HU-4.11).
  Stream<List<IncidentModel>> watchAll() {
    return _incidents.snapshots().map(
      (query) => [for (final doc in query.docs) ?_tryParse(doc)],
    );
  }

  /// Escucha las incidencias creadas desde [start] (incluido) hasta [end]
  /// (excluido), para las estadísticas (HU-4.12). Un rango sobre un solo
  /// campo no necesita índice compuesto.
  Stream<List<IncidentModel>> watchCreatedBetween(
    DateTime start,
    DateTime end,
  ) {
    return _incidents
        .where(
          'fechaCreacion',
          isGreaterThanOrEqualTo: Timestamp.fromDate(start),
        )
        .where('fechaCreacion', isLessThan: Timestamp.fromDate(end))
        .snapshots()
        .map((query) => [for (final doc in query.docs) ?_tryParse(doc)]);
  }

  static IncidentModel? _tryParse(DocumentSnapshot<Map<String, dynamic>> doc) {
    try {
      return IncidentModel.fromFirestore(doc);
    } on FormatException {
      return null;
    }
  }

  /// Nombre del usuario [uid], o `null` si no existe.
  Future<String?> userName(String uid) async {
    final doc = await _users.doc(uid).get();
    return doc.data()?['nombre'] as String?;
  }

  /// Nombre para mostrar de la vivienda [id], o `null` si no existe.
  Future<String?> housingLabel(String id) async =>
      _labelOf(await _housings.doc(id).get());

  /// Técnicos con cuenta activa y estado Disponible (HU-4.9). Un técnico
  /// sin el campo `disponible` no se considera disponible.
  Future<List<UserModel>> availableTechnicians() async {
    final query = await _users
        .where('rol', isEqualTo: UserRole.technician.value)
        .where('estadoCuenta', isEqualTo: AccountStatus.active.value)
        .get();
    final technicians = <UserModel>[];
    for (final doc in query.docs) {
      try {
        final user = UserModel.fromFirestore(doc);
        if (user.available == true) technicians.add(user);
      } on FormatException {
        continue;
      }
    }
    technicians.sort((a, b) => a.name.compareTo(b.name));
    return technicians;
  }

  /// Asigna el técnico y la hora estimada. En la misma transacción el
  /// técnico queda no disponible y se avisa al residente y al técnico.
  Future<void> assign({
    required String incidentId,
    required String technicianId,
    required DateTime estimatedTime,
  }) {
    return _firestore.runTransaction((transaction) async {
      final incidentRef = _incidents.doc(incidentId);
      final technicianRef = _users.doc(technicianId);
      final incidentDoc = await transaction.get(incidentRef);
      final technicianDoc = await transaction.get(technicianRef);

      AssignmentPlan.validate(
        incident: incidentDoc.data(),
        technician: technicianDoc.data(),
        now: DateTime.now(),
      );
      final incident = incidentDoc.data()!;
      final technician = technicianDoc.data()!;

      // Las lecturas van antes de cualquier escritura de la transacción.
      final housingId = incident['viviendaId'] as String? ?? '';
      final housingDoc = housingId.isEmpty
          ? null
          : await transaction.get(_housings.doc(housingId));
      // Al que la registró y al residente activo de la vivienda, si pueden
      // recibir avisos.
      final residentIds = await _notifier.reachable(
        transaction,
        NotificationRecipients.residents(
          createdBy: incident['creadaPor'] as String?,
          activeResidentId: housingDoc?.data()?['residenteActivoId'] as String?,
        ),
      );

      final reportNumber = Incident.formatReportNumber(
        (incident['folio'] as num?)?.toInt() ?? 0,
      );
      final title = incident['nombre'] as String? ?? '';
      final technicianName = technician['nombre'] as String? ?? 'Técnico';

      transaction.update(
        incidentRef,
        AssignmentPlan.incidentUpdate(
          technicianId: technicianId,
          estimatedTime: estimatedTime,
        ),
      );
      transaction.update(technicianRef, AssignmentPlan.technicianUpdate);

      for (final residentId in residentIds) {
        transaction.set(
          _notifications.doc(),
          AssignmentPlan.residentNotice(
            residentId: residentId,
            incidentId: incidentId,
            reportNumber: reportNumber,
            title: title,
            technicianName: technicianName,
            estimatedTime: estimatedTime,
          ),
        );
      }
      transaction.set(
        _notifications.doc(),
        AssignmentPlan.technicianNotice(
          technicianId: technicianId,
          incidentId: incidentId,
          reportNumber: reportNumber,
          title: title,
          typeLabel:
              IncidentType.fromValue(incident['tipo'] as String?)?.label ??
              IncidentType.other.label,
          housingLabel: _labelOf(housingDoc) ?? 'Sin registrar',
          description: incident['detalles'] as String? ?? '',
          estimatedTime: estimatedTime,
        ),
      );
    });
  }

  /// Rechaza la incidencia con el [comment] del administrador y avisa al
  /// residente que la registró y al residente activo de la vivienda. No se
  /// asigna técnico.
  Future<void> reject({required String incidentId, required String comment}) {
    return _firestore.runTransaction((transaction) async {
      final incidentRef = _incidents.doc(incidentId);
      final incidentDoc = await transaction.get(incidentRef);
      RejectionPlan.validate(incidentDoc.data());
      final incident = incidentDoc.data()!;

      // Las lecturas van antes de cualquier escritura de la transacción.
      final housingId = incident['viviendaId'] as String? ?? '';
      final housingDoc = housingId.isEmpty
          ? null
          : await transaction.get(_housings.doc(housingId));
      // Al que la registró y al residente activo de la vivienda, si pueden
      // recibir avisos.
      final residentIds = await _notifier.reachable(
        transaction,
        NotificationRecipients.residents(
          createdBy: incident['creadaPor'] as String?,
          activeResidentId: housingDoc?.data()?['residenteActivoId'] as String?,
        ),
      );

      final reportNumber = Incident.formatReportNumber(
        (incident['folio'] as num?)?.toInt() ?? 0,
      );

      transaction.update(
        incidentRef,
        RejectionPlan.incidentUpdate(comment: comment),
      );

      // Con el motivo del rechazo.
      for (final residentId in residentIds) {
        transaction.set(
          _notifications.doc(),
          RejectionPlan.residentNotice(
            residentId: residentId,
            incidentId: incidentId,
            reportNumber: reportNumber,
            title: incident['nombre'] as String? ?? '',
            comment: comment,
          ),
        );
      }
    });
  }

  /// Reasigna una incidencia activa (Asignada o En proceso) a otro técnico
  /// disponible. Al terminar, si el técnico anterior ya no tiene incidencias
  /// activas, se le aplica la suspensión que estaba diferida (HU-7.4).
  Future<void> reassign({
    required String incidentId,
    required String newTechnicianId,
  }) {
    return _firestore.runTransaction((transaction) async {
      final incidentRef = _incidents.doc(incidentId);
      final newTechRef = _users.doc(newTechnicianId);
      final incidentDoc = await transaction.get(incidentRef);
      final newTechDoc = await transaction.get(newTechRef);

      final incident = incidentDoc.data();
      final newTech = newTechDoc.data();
      if (incident == null) throw const IncidentNotPendingException();
      final status = incident['estado'] as String?;
      if (status != IncidentStatus.assigned.value &&
          status != IncidentStatus.inProgress.value) {
        throw const IncidentNotPendingException();
      }
      if (!AssignmentPlan.canReceiveAssignment(newTech, now: DateTime.now())) {
        throw const TechnicianUnavailableException();
      }

      final oldTechId = incident['tecnicoId'] as String?;
      // Lecturas antes de escrituras.
      final housingId = incident['viviendaId'] as String? ?? '';
      final housingDoc = housingId.isEmpty
          ? null
          : await transaction.get(_housings.doc(housingId));
      final residentIds = await _notifier.reachable(
        transaction,
        NotificationRecipients.residents(
          createdBy: incident['creadaPor'] as String?,
          activeResidentId: housingDoc?.data()?['residenteActivoId'] as String?,
        ),
      );

      // Si el técnico anterior se queda sin incidencias activas, se le aplica
      // la suspensión diferida (HU-7.4). Su perfil se lee aquí porque
      // Firestore no permite leer después de escribir en la transacción.
      DocumentSnapshot<Map<String, dynamic>>? oldTechDoc;
      if (oldTechId != null && oldTechId != newTechnicianId) {
        final remaining = await _incidents
            .where('tecnicoId', isEqualTo: oldTechId)
            .where(
              'estado',
              whereIn: [
                IncidentStatus.assigned.value,
                IncidentStatus.inProgress.value,
              ],
            )
            .get();
        final stillActive = remaining.docs
            .where((d) => d.id != incidentId)
            .isNotEmpty;
        if (!stillActive) {
          oldTechDoc = await transaction.get(_users.doc(oldTechId));
        }
      }

      final reportNumber = Incident.formatReportNumber(
        (incident['folio'] as num?)?.toInt() ?? 0,
      );
      final title = incident['nombre'] as String? ?? '';
      final newTechName = newTech?['nombre'] as String? ?? 'Técnico';

      transaction.update(incidentRef, {'tecnicoId': newTechnicianId});
      transaction.update(newTechRef, AssignmentPlan.technicianUpdate);

      for (final residentId in residentIds) {
        transaction.set(
          _notifications.doc(),
          NotificationModel.newNotice(
            userId: residentId,
            type: NotificationType.incidentAssigned,
            title: 'Incidencia $reportNumber reasignada',
            message: '$newTechName atenderá "$title".',
            refId: incidentId,
          ),
        );
      }
      transaction.set(
        _notifications.doc(),
        AssignmentPlan.technicianNotice(
          technicianId: newTechnicianId,
          incidentId: incidentId,
          reportNumber: reportNumber,
          title: title,
          typeLabel:
              IncidentType.fromValue(incident['tipo'] as String?)?.label ??
              IncidentType.other.label,
          housingLabel: _labelOf(housingDoc) ?? 'Sin registrar',
          description: incident['detalles'] as String? ?? '',
          estimatedTime:
              (incident['horaEstimada'] as Timestamp?)?.toDate() ??
              DateTime.now(),
        ),
      );

      // El técnico anterior ya no tiene incidencias activas: se aplica su
      // suspensión diferida.
      if (oldTechDoc != null) {
        final changes = ConductSanctionPlan.applyPendingSuspension(
          oldTechDoc.data(),
          now: DateTime.now(),
        );
        if (changes.isNotEmpty) {
          transaction.update(oldTechDoc.reference, changes);
          final until = changes['suspendidaHasta'];
          if (until is Timestamp) {
            transaction.set(
              _notifications.doc(),
              NotificationNotices.accountSuspended(
                userId: oldTechDoc.id,
                from: DateTime.now(),
                until: until.toDate(),
              ),
            );
          }
        } else if (oldTechDoc.data()?['estadoCuenta'] ==
            AccountStatus.active.value) {
          // Sin sanción pendiente, vuelve a estar Disponible: se le marcó
          // como No disponible al asignarle la incidencia (HU-4.9).
          transaction.update(oldTechDoc.reference, {'disponible': true});
        }
      }
    });
  }

  static String? _labelOf(DocumentSnapshot<Map<String, dynamic>>? doc) {
    if (doc == null || !doc.exists) return null;
    try {
      return HousingModel.fromFirestore(doc).label;
    } on FormatException {
      return null;
    }
  }
}
