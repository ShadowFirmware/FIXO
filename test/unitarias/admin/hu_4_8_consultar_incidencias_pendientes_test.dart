import 'package:firebase_core/firebase_core.dart';
import 'package:fixo/app/routes/route_names.dart';
import 'package:fixo/core/errors/incident_failure.dart';
import 'package:fixo/core/theme/app_theme.dart';
import 'package:fixo/features/admin/data/datasources/incident_admin_remote_data_source.dart';
import 'package:fixo/features/admin/data/repositories/incident_admin_repository_impl.dart';
import 'package:fixo/features/admin/domain/entities/pending_incident.dart';
import 'package:fixo/features/admin/presentation/providers/pending_incidents_view_model.dart';
import 'package:fixo/features/admin/presentation/screens/admin_home_screen.dart';
import 'package:fixo/features/admin/presentation/screens/admin_pending_incidents_screen.dart';
import 'package:fixo/features/incidents/domain/entities/incident.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pending_incidents_fakes.dart';

/// HU-4.8 Consultar incidencias pendientes de asignación.
void main() {
  _pendingIncidentsViewModel();
  _incidentAdminRepositoryImpl();
  _adminPendingIncidentsScreen();
}

/// HU-4.8 Consultar incidencias pendientes de asignación: ViewModel.
void _pendingIncidentsViewModel() {
  late FakeIncidentAdminRepository repository;
  late PendingIncidentsViewModel viewModel;

  final items = [
    withNames(pendingIncident(1, createdAt: DateTime(2026, 10, 1))),
    withNames(
      pendingIncident(
        2,
        type: IncidentType.electricity,
        createdAt: DateTime(2026, 10, 2),
      ),
    ),
    withNames(pendingIncident(3, createdAt: DateTime(2026, 10, 3))),
    withNames(
      pendingIncident(
        4,
        type: IncidentType.structure,
        createdAt: DateTime(2026, 10, 4),
      ),
    ),
  ];

  setUp(() {
    repository = FakeIncidentAdminRepository();
    viewModel = PendingIncidentsViewModel(repository: repository)..start();
  });

  tearDown(() => viewModel.dispose());

  test('PU-416 inicia cargando y muestra lo que llega de Firestore', () async {
    expect(viewModel.isLoading, isTrue);
    repository.controller.add(items);
    await pumpEventQueue();
    expect(viewModel.isLoading, isFalse);
    expect(viewModel.all.map((p) => p.incident.folio), [1, 2, 3, 4]);
  });

  test('PU-417 el inicio muestra solo las 3 más antiguas', () async {
    repository.controller.add(items);
    await pumpEventQueue();
    expect(viewModel.preview.map((p) => p.incident.folio), [1, 2, 3]);
    expect(viewModel.hasMore, isTrue);
  });

  test('PU-418 filtra por tipo y al quitar el filtro vuelven todas', () async {
    repository.controller.add(items);
    await pumpEventQueue();
    viewModel.setTypeFilter(IncidentType.water);
    expect(viewModel.incidents.map((p) => p.incident.folio), [1, 3]);
    viewModel.setTypeFilter(IncidentType.other);
    expect(viewModel.incidents, isEmpty);
    viewModel.setTypeFilter(null);
    expect(viewModel.incidents, hasLength(4));
  });

  test(
    'PU-419 la que deja de estar pendiente desaparece sin recargar',
    () async {
      repository.controller.add(items);
      await pumpEventQueue();
      repository.controller.add(items.sublist(1));
      await pumpEventQueue();
      expect(viewModel.all.map((p) => p.incident.folio), [2, 3, 4]);
    },
  );

  test('PU-420 muestra el mensaje de error del repositorio', () async {
    repository.controller.addError(IncidentFailure.offline);
    await pumpEventQueue();
    expect(viewModel.isLoading, isFalse);
    expect(viewModel.errorMessage, IncidentFailure.offline.message);
  });

  test('PU-421 rechazar sin comentario no llama al repositorio', () async {
    final ok = await viewModel.reject(items.first, comment: '   ');
    expect(ok, isFalse);
    expect(viewModel.errorMessage, 'Escribe el motivo del rechazo');
    expect(repository.rejected, isEmpty);
  });

  test('PU-422 rechazar con comentario llama al repositorio', () async {
    final ok = await viewModel.reject(items.first, comment: 'No procede');
    expect(ok, isTrue);
    expect(repository.rejected, {'inc-1': 'No procede'});
    expect(viewModel.successMessage, 'Incidencia INC-0001 rechazada.');
  });

  test('PU-423 asignar exige técnico y hora estimada futura', () {
    expect(
      PendingIncidentsViewModel.validateAssignment(
        estimatedTime: DateTime(2030),
      ),
      'Selecciona un técnico',
    );
    expect(
      PendingIncidentsViewModel.validateAssignment(technicianId: 't1'),
      'Selecciona la hora estimada de llegada',
    );
    expect(
      PendingIncidentsViewModel.validateAssignment(
        technicianId: 't1',
        estimatedTime: DateTime(2026, 1, 1),
        now: DateTime(2026, 6, 1),
      ),
      'La hora estimada no puede ser en el pasado',
    );
  });

  test('PU-424 asignar con datos válidos llama al repositorio', () async {
    final ok = await viewModel.assign(
      items.first,
      technicianId: 'tec-1',
      estimatedTime: DateTime.now().add(const Duration(hours: 1)),
    );
    expect(ok, isTrue);
    expect(repository.assigned, {'inc-1': 'tec-1'});
    expect(viewModel.successMessage, 'Incidencia INC-0001 asignada.');
  });

  test('PU-425 si ya no está pendiente se muestra el aviso', () async {
    repository.actionError = IncidentFailure.notPending;
    final ok = await viewModel.assign(
      items.first,
      technicianId: 'tec-1',
      estimatedTime: DateTime.now().add(const Duration(hours: 1)),
    );
    expect(ok, isFalse);
    expect(viewModel.errorMessage, IncidentFailure.notPending.message);
  });
}

/// HU-4.8 Consultar incidencias pendientes de asignación: repositorio.
void _incidentAdminRepositoryImpl() {
  late FakeIncidentAdminRemoteDataSource remote;
  late IncidentAdminRepositoryImpl repository;

  setUp(() {
    remote = FakeIncidentAdminRemoteDataSource()
      ..userNames = {'res-ana': 'Ana López'}
      ..housingLabels = {'viv-4b': 'Torre A – 4B'};
    repository = IncidentAdminRepositoryImpl(remote: remote);
  });

  test(
    'PU-426 ordena de la más antigua a la más reciente; sin fecha al final',
    () async {
      final next = repository.watchPending().first;
      remote.controller.add([
        pendingIncident(3, createdAt: DateTime(2026, 10, 3)),
        pendingIncident(4),
        pendingIncident(1, createdAt: DateTime(2026, 10, 1)),
        pendingIncident(2, createdAt: DateTime(2026, 10, 2)),
      ]);
      final list = await next;
      expect(list.map((p) => p.incident.folio), [1, 2, 3, 4]);
    },
  );

  test('PU-427 a igual fecha se ordena por número de reporte', () async {
    final date = DateTime(2026, 10, 1, 9);
    final next = repository.watchPending().first;
    remote.controller.add([
      pendingIncident(5, createdAt: date),
      pendingIncident(2, createdAt: date),
    ]);
    expect((await next).map((p) => p.incident.folio), [2, 5]);
  });

  test('PU-428 agrega el departamento y el nombre de quien reportó', () async {
    final next = repository.watchPending().first;
    remote.controller.add([
      pendingIncident(1, createdAt: DateTime(2026, 10, 1)),
      pendingIncident(2, housingId: 'no-existe', createdBy: 'no-existe'),
    ]);
    final list = await next;
    expect(list[0].housingLabel, 'Torre A – 4B');
    expect(list[0].reporterName, 'Ana López');
    expect(list[1].housingLabel, 'Sin registrar');
    expect(list[1].reporterName, 'Sin registrar');
  });

  test('PU-429 no vuelve a leer el nombre del mismo usuario', () async {
    final updates = <List<PendingIncident>>[];
    final sub = repository.watchPending().listen(updates.add);
    remote.controller.add([pendingIncident(1), pendingIncident(2)]);
    await pumpEventQueue();
    remote.controller.add([pendingIncident(2)]);
    await pumpEventQueue();
    await sub.cancel();
    expect(updates, hasLength(2));
    expect(remote.userReads, ['res-ana']);
  });

  test('PU-430 sin conexión se traduce al mensaje correspondiente', () async {
    final error = repository.watchPending().first;
    remote.controller.addError(
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
    );
    await expectLater(error, throwsA(IncidentFailure.offline));
  });

  test('PU-431 errores de asignar y rechazar se traducen', () async {
    remote.actionError = const IncidentNotPendingException();
    await expectLater(
      repository.reject(incidentId: 'inc-1', comment: 'x'),
      throwsA(IncidentFailure.notPending),
    );
    remote.actionError = const TechnicianUnavailableException();
    await expectLater(
      repository.assign(
        incidentId: 'inc-1',
        technicianId: 'tec-1',
        estimatedTime: DateTime(2030),
      ),
      throwsA(IncidentFailure.technicianUnavailable),
    );
  });

  test(
    'PU-432 el comentario de rechazo se guarda sin espacios extra',
    () async {
      await repository.reject(incidentId: 'inc-1', comment: '  No procede  ');
      expect(remote.lastComment, 'No procede');
    },
  );
}

/// HU-4.8 Consultar incidencias pendientes de asignación: interfaz.
void _adminPendingIncidentsScreen() {
  late FakeIncidentAdminRepository repository;
  late PendingIncidentsViewModel viewModel;

  final items = [
    withNames(
      pendingIncident(
        1,
        createdAt: DateTime(2026, 10, 1, 9, 30),
        evidence: const ['https://res.cloudinary.com/x/image/upload/a.jpg'],
      ),
    ),
    withNames(
      pendingIncident(
        2,
        type: IncidentType.electricity,
        createdAt: DateTime(2026, 10, 2),
      ),
    ),
    withNames(pendingIncident(3, createdAt: DateTime(2026, 10, 3))),
    withNames(
      pendingIncident(
        4,
        type: IncidentType.structure,
        createdAt: DateTime(2026, 10, 4),
      ),
    ),
  ];

  setUp(() {
    repository = FakeIncidentAdminRepository();
    viewModel = PendingIncidentsViewModel(repository: repository);
  });

  tearDown(() => viewModel.dispose());

  Widget app(Widget home) => MaterialApp(
    theme: AppTheme.light,
    home: home,
    routes: {
      RouteNames.adminPendingIncidents: (_) =>
          const Scaffold(body: Text('Pantalla de reportes pendientes')),
    },
  );

  Future<void> emit(WidgetTester tester) async {
    repository.controller.add(items);
    await tester.pumpAndSettle();
  }

  void useDesktop(WidgetTester tester) {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('PU-433 inicio: muestra 3 pendientes y el botón "Ver más"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(AdminHomeScreen(viewModel: viewModel)));
    await emit(tester);

    expect(find.text('Incidencia 1'), findsOneWidget);
    expect(find.text('Incidencia 3'), findsOneWidget);
    expect(find.text('Incidencia 4'), findsNothing);

    await tester.scrollUntilVisible(find.text('Ver más'), 200);
    await tester.tap(find.text('Ver más'));
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de reportes pendientes'), findsOneWidget);
  });

  testWidgets('PU-434 inicio sin pendientes muestra el aviso', (tester) async {
    await tester.pumpWidget(app(AdminHomeScreen(viewModel: viewModel)));
    repository.controller.add(const []);
    await tester.pumpAndSettle();
    expect(find.text('No hay reportes por el momento'), findsOneWidget);
  });

  testWidgets('PU-435 tabla: columnas, datos y opciones', (tester) async {
    useDesktop(tester);
    await tester.pumpWidget(
      app(AdminPendingIncidentsScreen(viewModel: viewModel)),
    );
    await emit(tester);

    for (final column in [
      'No. reporte',
      'Nombre',
      'Tipo',
      'Detalles',
      'Evidencias',
      'Departamento',
      'Reportó',
      'Fecha de creación',
      'Opciones',
    ]) {
      expect(find.text(column), findsOneWidget);
    }
    expect(find.text('INC-0001'), findsOneWidget);
    expect(find.text('Detalles de la incidencia 1'), findsOneWidget);
    expect(find.text('1 (ver)'), findsOneWidget);
    expect(find.text('1 de octubre de 2026, 9:30 a. m.'), findsOneWidget);
    expect(find.text('Torre A – 4B'), findsNWidgets(4));
    expect(find.text('Ana López'), findsNWidgets(4));
    expect(find.text('Asignar'), findsNWidgets(4));
    expect(find.text('Rechazar'), findsNWidgets(4));
  });

  testWidgets('PU-436 filtro por tipo', (tester) async {
    useDesktop(tester);
    await tester.pumpWidget(
      app(AdminPendingIncidentsScreen(viewModel: viewModel)),
    );
    await emit(tester);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Luz'));
    await tester.pumpAndSettle();
    expect(find.text('INC-0002'), findsOneWidget);
    expect(find.text('INC-0001'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Otros'));
    await tester.pumpAndSettle();
    expect(
      find.text('No hay incidencias pendientes de tipo Otros'),
      findsOneWidget,
    );
  });

  testWidgets('PU-437 rechazar exige motivo y confirmación', (tester) async {
    await tester.pumpWidget(
      app(AdminPendingIncidentsScreen(viewModel: viewModel)),
    );
    await emit(tester);

    await tester.tap(find.text('Rechazar').first);
    await tester.pumpAndSettle();
    // El último es el del formulario o la confirmación que está al frente.
    final dialogButton = find.widgetWithText(ElevatedButton, 'Rechazar').last;

    await tester.tap(dialogButton);
    await tester.pumpAndSettle();
    expect(find.text('Escribe el motivo del rechazo'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'No procede');
    await tester.tap(dialogButton);
    await tester.pumpAndSettle();
    expect(find.text('Confirmar rechazo'), findsOneWidget);

    await tester.tap(dialogButton);
    await tester.pumpAndSettle();
    expect(repository.rejected, {'inc-1': 'No procede'});
    expect(find.text('Incidencia INC-0001 rechazada.'), findsOneWidget);
  });

  testWidgets('PU-438 sin técnicos disponibles se muestra el aviso', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(AdminPendingIncidentsScreen(viewModel: viewModel)),
    );
    await emit(tester);

    await tester.tap(find.text('Asignar').first);
    await tester.pumpAndSettle();
    expect(
      find.text('No hay técnicos disponibles en este momento.'),
      findsOneWidget,
    );
  });
}
