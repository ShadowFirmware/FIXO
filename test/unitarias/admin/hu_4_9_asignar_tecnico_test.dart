import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fixo/core/errors/incident_failure.dart';
import 'package:fixo/core/theme/app_theme.dart';
import 'package:fixo/features/admin/data/datasources/incident_admin_remote_data_source.dart';
import 'package:fixo/features/admin/data/models/assignment_plan.dart';
import 'package:fixo/features/admin/presentation/providers/pending_incidents_view_model.dart';
import 'package:fixo/features/admin/presentation/widgets/assign_incident_dialog.dart';
import 'package:fixo/features/admin/presentation/widgets/estimated_time_field.dart';
import 'package:fixo/features/admin/presentation/widgets/pending_incident_widgets.dart';
import 'package:fixo/features/auth/data/models/user_model.dart';
import 'package:fixo/features/auth/domain/entities/app_user.dart';
import 'package:fixo/features/incidents/domain/entities/incident.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pending_incidents_fakes.dart';

/// HU-4.9 Asignar un técnico y establecer hora estimada.
void main() {
  _assignmentPlan();
  _assignIncident();
  _recommendedTechnicians();
}

/// HU-4.9 Asignar un técnico y establecer hora estimada: reglas y datos que
/// se guardan en Firestore.
void _assignmentPlan() {
  final now = DateTime(2026, 11, 2, 10);
  final arrival = DateTime(2026, 11, 2, 16, 30);

  const pending = {'estado': 'pendiente', 'folio': 7, 'nombre': 'Fuga'};

  Map<String, dynamic> technician({
    String role = 'tecnico',
    String account = 'activa',
    Object? available = true,
    DateTime? suspendedUntil,
  }) => {
    'rol': role,
    'estadoCuenta': account,
    'disponible': ?available,
    if (suspendedUntil != null)
      'suspendidaHasta': Timestamp.fromDate(suspendedUntil),
  };

  test('PU-439 solo se asigna una incidencia que sigue pendiente', () {
    for (final incident in [
      null,
      {'estado': 'asignada'},
    ]) {
      expect(
        () => AssignmentPlan.validate(
          incident: incident,
          technician: technician(),
          now: now,
        ),
        throwsA(isA<IncidentNotPendingException>()),
      );
    }
    AssignmentPlan.validate(
      incident: pending,
      technician: technician(),
      now: now,
    );
  });

  test('PU-440 no se asignan técnicos suspendidos, deshabilitados, dados de '
      'baja, no disponibles o con otro rol', () {
    final invalid = {
      'no existe': null,
      'suspendido': technician(account: 'suspendida'),
      'deshabilitado': technician(account: 'deshabilitada'),
      'dado de baja': technician(account: 'baja'),
      'no disponible': technician(available: false),
      'sin estado de disponibilidad': technician(available: null),
      'residente': technician(role: 'residente'),
      'suspensión vigente': technician(
        suspendedUntil: now.add(const Duration(days: 3)),
      ),
    };

    for (final MapEntry(:key, :value) in invalid.entries) {
      expect(
        AssignmentPlan.canReceiveAssignment(value, now: now),
        isFalse,
        reason: key,
      );
      expect(
        () => AssignmentPlan.validate(
          incident: pending,
          technician: value,
          now: now,
        ),
        throwsA(isA<TechnicianUnavailableException>()),
        reason: key,
      );
    }

    expect(
      AssignmentPlan.canReceiveAssignment(
        technician(suspendedUntil: now.subtract(const Duration(days: 1))),
        now: now,
      ),
      isTrue,
    );
  });

  test('PU-441 la incidencia pasa de Pendiente a Asignada con el técnico y '
      'la hora estimada', () {
    final update = AssignmentPlan.incidentUpdate(
      technicianId: 'tec-1',
      estimatedTime: arrival,
    );

    expect(update['estado'], 'asignada');
    expect(update['tecnicoId'], 'tec-1');
    expect(update['horaEstimada'], Timestamp.fromDate(arrival));
    expect(update['fechaAsignacion'], isA<FieldValue>());
  });

  test('PU-442 el técnico queda No disponible', () {
    expect(AssignmentPlan.technicianUpdate, {'disponible': false});
  });

  test('PU-443 el residente recibe el nombre del técnico y la hora '
      'estimada', () {
    final notice = AssignmentPlan.residentNotice(
      residentId: 'res-ana',
      incidentId: 'inc-7',
      reportNumber: 'INC-0007',
      title: 'Fuga en baño',
      technicianName: 'Juan Pérez',
      estimatedTime: arrival,
    );

    expect(notice['usuarioId'], 'res-ana');
    expect(notice['tipo'], IncidentAdminRemoteDataSource.assignedType);
    expect(notice['refId'], 'inc-7');
    expect(notice['leida'], isFalse);
    expect(notice['titulo'], 'Incidencia INC-0007 asignada');
    expect(
      notice['mensaje'],
      'Juan Pérez atenderá "Fuga en baño". Hora estimada de llegada: '
      '2 de noviembre de 2026, 4:30 p. m.',
    );
  });

  test('PU-444 el técnico recibe los detalles de la incidencia', () {
    final notice = AssignmentPlan.technicianNotice(
      technicianId: 'tec-1',
      incidentId: 'inc-7',
      reportNumber: 'INC-0007',
      title: 'Fuga en baño',
      typeLabel: 'Agua',
      housingLabel: 'Torre A – 4B',
      description: 'Gotea la llave ${'muy ' * 60}seguido',
      estimatedTime: arrival,
    );
    final message = notice['mensaje'] as String;

    expect(notice['usuarioId'], 'tec-1');
    expect(notice['titulo'], 'Nueva asignación INC-0007');
    expect(
      message,
      startsWith(
        'Se te asignó "Fuga en baño" (Agua) en '
        'Torre A – 4B. Detalles: Gotea la llave muy',
      ),
    );
    // La descripción larga se recorta.
    expect(message, contains('…'));
    expect(message, isNot(contains('seguido')));
    expect(
      message,
      endsWith('Hora estimada de llegada: 2 de noviembre de 2026, 4:30 p. m.'),
    );
  });
}

/// HU-4.9 Asignar un técnico y establecer hora estimada: formulario.
void _assignIncident() {
  const juan = UserModel(
    uid: 'tec-juan',
    name: 'Juan Pérez',
    email: 'juan@correo.com',
    phone: '7774445566',
    role: UserRole.technician,
    accountStatus: AccountStatus.active,
    specialty: 'plomería',
    available: true,
  );
  const luis = UserModel(
    uid: 'tec-luis',
    name: 'Luis Ruiz',
    email: 'luis@correo.com',
    phone: '',
    role: UserRole.technician,
    accountStatus: AccountStatus.active,
    available: true,
  );

  final pending = withNames(
    pendingIncident(1, createdAt: DateTime(2026, 11, 1, 9, 30)),
  );

  late FakeIncidentAdminRepository repository;
  late PendingIncidentsViewModel viewModel;

  setUp(() {
    repository = FakeIncidentAdminRepository()
      ..technicians = const [juan, luis];
    viewModel = PendingIncidentsViewModel(repository: repository);
  });

  tearDown(() => viewModel.dispose());

  /// Pantalla con un botón que abre el formulario de asignación.
  Future<void> openForm(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  PendingIncidentActions(context, viewModel).assign(pending),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Finder confirmButton() => find.widgetWithText(ElevatedButton, 'Asignar');

  test('PU-445 la hora estimada no puede ser pasada ni a más de 30 días', () {
    final now = DateTime(2026, 11, 2, 10);
    String? validate(DateTime? time) =>
        PendingIncidentsViewModel.validateEstimatedTime(time, now: now);

    expect(validate(null), 'Selecciona la hora estimada de llegada');
    expect(
      validate(DateTime(2026, 11, 2, 9, 59)),
      'La hora estimada no puede ser en el pasado',
    );
    expect(validate(DateTime(2026, 11, 2, 16)), isNull);
    expect(validate(DateTime(2026, 12, 2, 23, 59)), isNull);
    expect(
      validate(DateTime(2026, 12, 3)),
      'La hora estimada no puede ser después de 30 días',
    );
    expect(
      PendingIncidentsViewModel.validateAssignment(
        technicianId: null,
        estimatedTime: DateTime(2026, 11, 2, 16),
        now: now,
      ),
      'Selecciona un técnico',
    );
  });

  test('PU-446 la hora sugerida es dentro de una hora, al siguiente '
      'cuarto', () {
    expect(
      EstimatedTimeField.suggestedTime(DateTime(2026, 11, 2, 10, 7)),
      DateTime(2026, 11, 2, 11, 15),
    );
    expect(
      EstimatedTimeField.suggestedTime(DateTime(2026, 11, 2, 23, 50)),
      DateTime(2026, 11, 3, 1),
    );
  });

  testWidgets('PU-447 el formulario muestra la incidencia y los técnicos '
      'disponibles, y pide técnico y hora', (tester) async {
    await openForm(tester);

    expect(find.text('Asignar INC-0001'), findsOneWidget);
    expect(find.text('Incidencia 1'), findsOneWidget);
    expect(find.text('Agua · Torre A – 4B'), findsOneWidget);
    expect(find.text('Juan Pérez'), findsOneWidget);
    // "plomería" (texto libre) se muestra como Agua y, como la incidencia
    // es de Agua, Juan aparece primero y recomendado.
    expect(find.text('Agua · 7774445566'), findsOneWidget);
    expect(
      find.byKey(const Key('assign.recommended.tec-juan')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('assign.recommended.tec-luis')), findsNothing);
    expect(find.text('Sin especialidad'), findsOneWidget);

    await tester.tap(confirmButton());
    await tester.pumpAndSettle();
    expect(find.text('Selecciona un técnico'), findsOneWidget);

    await tester.tap(find.byKey(const Key('assign.technician.tec-juan')));
    await tester.pumpAndSettle();
    await tester.tap(confirmButton());
    await tester.pumpAndSettle();
    expect(find.text('Selecciona la hora estimada de llegada'), findsOneWidget);
    expect(repository.assigned, isEmpty);
  });

  testWidgets('PU-448 al confirmar se asigna con el técnico y la hora '
      'elegidos', (tester) async {
    await openForm(tester);

    await tester.tap(find.byKey(const Key('assign.technician.tec-luis')));
    await tester.tap(find.byKey(const Key('assign.estimatedTime')));
    await tester.pumpAndSettle();
    // Selectores de fecha y de hora con la hora sugerida.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(confirmButton());
    await tester.pumpAndSettle();

    expect(repository.assigned, {'inc-1': 'tec-luis'});
    expect(find.text('Incidencia INC-0001 asignada.'), findsOneWidget);
  });

  testWidgets('PU-449 si falla la consulta de técnicos se puede '
      'reintentar', (tester) async {
    repository.techniciansError = IncidentFailure.offline;
    await openForm(tester);

    expect(find.text(IncidentFailure.offline.message), findsOneWidget);
    await tester.tap(find.byKey(const Key('assign.retry')));
    await tester.pumpAndSettle();

    expect(repository.technicianLoads, 2);
    expect(find.text('Juan Pérez'), findsOneWidget);
  });

  testWidgets('PU-450 si el técnico dejó de estar disponible se avisa', (
    tester,
  ) async {
    repository.actionError = IncidentFailure.technicianUnavailable;
    await openForm(tester);

    await tester.tap(find.byKey(const Key('assign.technician.tec-juan')));
    await tester.tap(find.byKey(const Key('assign.estimatedTime')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(confirmButton());
    await tester.pumpAndSettle();

    expect(
      find.text(IncidentFailure.technicianUnavailable.message),
      findsOneWidget,
    );
  });
}

/// Técnicos recomendados por especialidad al asignar (HU-4.9).
void _recommendedTechnicians() {
  AppUser technician(String uid, String? specialty) => AppUser(
    uid: uid,
    name: uid,
    email: '$uid@correo.com',
    phone: '7774445566',
    role: UserRole.technician,
    accountStatus: AccountStatus.active,
    specialty: specialty,
    available: true,
  );

  test('PU-756 los técnicos de la especialidad de la incidencia van primero '
      'y no se oculta a ninguno', () {
    final technicians = [
      technician('ana', 'Luz'),
      technician('beto', 'Plomería'),
      technician('caro', null),
      technician('dani', 'Luz, Agua'),
    ];

    final water = AssignIncidentDialog.recommendedFirst(
      technicians,
      IncidentType.water,
    );
    // Primero los de Agua, en el orden en que llegaron; después los demás.
    expect(water.map((t) => t.uid), ['beto', 'dani', 'ana', 'caro']);

    final structure = AssignIncidentDialog.recommendedFirst(
      technicians,
      IncidentType.structure,
    );
    // Si nadie coincide, se conserva el orden.
    expect(structure.map((t) => t.uid), ['ana', 'beto', 'caro', 'dani']);
  });
}
