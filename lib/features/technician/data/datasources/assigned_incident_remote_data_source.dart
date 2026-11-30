import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../../core/constants/firestore_collections.dart';
import '../../../auth/domain/entities/app_user.dart';
import '../../../housing/data/models/housing_model.dart';
import '../../../housing/domain/entities/housing.dart';
import '../../../incidents/data/models/incident_model.dart';
import '../../../incidents/domain/entities/incident.dart';
import '../../../notifications/data/datasources/notification_remote_data_source.dart';
import '../../../notifications/domain/entities/notification_recipients.dart';
import '../models/finalize_plan.dart';
import '../models/solution_plan.dart';
import '../models/start_attention_plan.dart';

/// Acceso a Firestore para las incidencias asignadas al técnico (HU-3.3).
class AssignedIncidentRemoteDataSource {
  AssignedIncidentRemoteDataSource({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;

  // Se resuelve al usarse para que crear la clase no requiera Firebase
  // inicializado (por ejemplo, en pruebas de widgets).
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _incidents =>
      _firestore.collection(FirestoreCollections.incidents);

  /// Escucha las incidencias asignadas al técnico [technicianId], en
  /// cualquier estado. El estado se filtra en la app para no necesitar un
  /// índice compuesto en Firestore.
  Stream<List<IncidentModel>> watchByTechnician(String technicianId) {
    return _incidents
        .where('tecnicoId', isEqualTo: technicianId)
        .snapshots()
        .map((query) => [for (final doc in query.docs) ?_tryParse(doc)]);
  }

  /// Escucha las incidencias que el técnico [technicianId] finalizó como
  /// resueltas (HU-3.8). Dos filtros de igualdad no necesitan índice
  /// compuesto en Firestore; el orden se da en la app.
  Stream<List<IncidentModel>> watchResolvedByTechnician(String technicianId) {
    return _incidents
        .where('tecnicoId', isEqualTo: technicianId)
        .where('estado', isEqualTo: IncidentStatus.resolved.value)
        .snapshots()
        .map((query) => [for (final doc in query.docs) ?_tryParse(doc)]);
  }

  /// Escucha el documento `incidencias/{id}`: emite cada cambio, o `null`
  /// si no existe.
  Stream<IncidentModel?> watchById(String id) {
    return _incidents
        .doc(id)
        .snapshots()
        .map((doc) => doc.exists ? IncidentModel.fromFirestore(doc) : null);
  }

  /// Un documento con un tipo o estado que no existe (por ejemplo,
  /// capturado a mano) se omite para no dejar vacía la lista del técnico.
  static IncidentModel? _tryParse(DocumentSnapshot<Map<String, dynamic>> doc) {
    try {
      return IncidentModel.fromFirestore(doc);
    } on FormatException {
      return null;
    }
  }

  /// Vivienda [id], o `null` si no existe.
  Future<Housing?> housing(String id) async {
    final doc = await _firestore
        .collection(FirestoreCollections.housings)
        .doc(id)
        .get();
    if (!doc.exists) return null;
    try {
      return HousingModel.fromFirestore(doc);
    } on FormatException {
      return null;
    }
  }

  /// Nombre, teléfono y correo del usuario [uid], y si su cuenta está dada de
  /// baja, o `null` si no existe.
  Future<({String? name, String? phone, String? email, bool removed})?> contact(
    String uid,
  ) async {
    final doc = await _firestore
        .collection(FirestoreCollections.users)
        .doc(uid)
        .get();
    final data = doc.data();
    if (data == null) return null;
    return (
      name: data['nombre'] as String?,
      phone: data['telefono'] as String?,
      email: data['correo'] as String?,
      removed: data['estadoCuenta'] == AccountStatus.removed.value,
    );
  }

  /// UIDs de los administradores activos, para avisarles (HU-3.5).
  Future<List<String>> activeAdminIds() =>
      NotificationRemoteDataSource(firestore: _firestoreOverride)
          .activeAdminIds();

  /// Pasa la incidencia de Asignada a En proceso y avisa al residente y a
  /// los administradores [adminIds], en una sola transacción. Lanza las
  /// excepciones de [StartAttentionPlan] si la incidencia no se puede
  /// comenzar.
  Future<void> startAttention({
    required String incidentId,
    required String technicianId,
    List<String> adminIds = const [],
  }) {
    return _firestore.runTransaction((transaction) async {
      final incidentRef = _incidents.doc(incidentId);
      final incidentDoc = await transaction.get(incidentRef);
      final technicianDoc = await transaction.get(
        _firestore.collection(FirestoreCollections.users).doc(technicianId),
      );
      final incident = incidentDoc.data();
      StartAttentionPlan.validate(
        incident: incident,
        technician: technicianDoc.data(),
        technicianId: technicianId,
        now: DateTime.now(),
      );

      // Las lecturas van antes de cualquier escritura de la transacción.
      final residentIds = await _residentsToNotify(transaction, incident!);

      transaction.update(incidentRef, StartAttentionPlan.incidentUpdate);

      final notifications = _firestore.collection(
        FirestoreCollections.notifications,
      );
      for (final userId in {...residentIds, ...adminIds}) {
        transaction.set(
          notifications.doc(),
          StartAttentionPlan.notice(
            userId: userId,
            incidentId: incidentId,
            reportNumber: Incident.formatReportNumber(
              (incident['folio'] as num?)?.toInt() ?? 0,
            ),
            title: incident['nombre'] as String? ?? '',
            technicianName:
                technicianDoc.data()?['nombre'] as String? ?? 'El técnico',
          ),
        );
      }
    });
  }

  /// Registra la solución (HU-3.6) con las URLs de las evidencias, en una
  /// transacción que antes revisa las reglas de [SolutionPlan]. La
  /// incidencia sigue En proceso hasta que el técnico la finaliza (HU-3.7).
  Future<void> registerSolution({
    required String incidentId,
    required String technicianId,
    required String solution,
    required List<String> evidenceUrls,
  }) {
    return _firestore.runTransaction((transaction) async {
      final incidentRef = _incidents.doc(incidentId);
      final incidentDoc = await transaction.get(incidentRef);
      final technicianDoc = await transaction.get(
        _firestore.collection(FirestoreCollections.users).doc(technicianId),
      );
      SolutionPlan.validate(
        incident: incidentDoc.data(),
        technician: technicianDoc.data(),
        technicianId: technicianId,
        now: DateTime.now(),
      );

      transaction.update(
        incidentRef,
        SolutionPlan.incidentUpdate(
          solution: solution,
          evidenceUrls: evidenceUrls,
        ),
      );
    });
  }

  /// Finaliza la incidencia como resuelta (HU-3.7) en una sola transacción:
  /// revisa las reglas de [FinalizePlan], cambia el estado, cierra el chat,
  /// deja al técnico Disponible y avisa al residente y a los administradores
  /// [adminIds].
  Future<void> finalize({
    required String incidentId,
    required String technicianId,
    List<String> adminIds = const [],
  }) {
    return _firestore.runTransaction((transaction) async {
      final incidentRef = _incidents.doc(incidentId);
      final incidentDoc = await transaction.get(incidentRef);
      final technicianRef = _firestore
          .collection(FirestoreCollections.users)
          .doc(technicianId);
      final technicianDoc = await transaction.get(technicianRef);
      final incident = incidentDoc.data();
      FinalizePlan.validate(
        incident: incident,
        technician: technicianDoc.data(),
        technicianId: technicianId,
        now: DateTime.now(),
      );

      // Las lecturas van antes de cualquier escritura de la transacción.
      final residentIds = await _residentsToNotify(transaction, incident!);

      transaction
        ..update(incidentRef, FinalizePlan.incidentUpdate)
        ..update(technicianRef, FinalizePlan.technicianUpdate);

      final notifications = _firestore.collection(
        FirestoreCollections.notifications,
      );
      for (final userId in {...residentIds, ...adminIds}) {
        transaction.set(
          notifications.doc(),
          FinalizePlan.notice(
            userId: userId,
            incidentId: incidentId,
            reportNumber: Incident.formatReportNumber(
              (incident['folio'] as num?)?.toInt() ?? 0,
            ),
            title: incident['nombre'] as String? ?? '',
            technicianName:
                technicianDoc.data()?['nombre'] as String? ?? 'El técnico',
            solution: incident['solucion'] as String? ?? '',
          ),
        );
      }
    });
  }

  /// El residente que registró [incident] y el residente activo de su
  /// vivienda, si pueden recibir avisos (HU-6.1).
  Future<List<String>> _residentsToNotify(
    Transaction transaction,
    Map<String, dynamic> incident,
  ) async {
    final housingId = incident['viviendaId'] as String? ?? '';
    final housing = housingId.isEmpty
        ? null
        : await transaction.get(
            _firestore.collection(FirestoreCollections.housings).doc(housingId),
          );
    return NotificationRemoteDataSource(firestore: _firestoreOverride)
        .reachable(
          transaction,
          NotificationRecipients.residents(
            createdBy: incident['creadaPor'] as String?,
            activeResidentId: housing?.data()?['residenteActivoId'] as String?,
          ),
        );
  }
}
