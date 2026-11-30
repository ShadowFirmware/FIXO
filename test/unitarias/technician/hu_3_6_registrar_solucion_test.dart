import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fixo/app/routes/route_names.dart';
import 'package:fixo/core/errors/incident_failure.dart';
import 'package:fixo/core/theme/app_theme.dart';
import 'package:fixo/core/utils/date_formats.dart';
import 'package:fixo/core/utils/validators.dart';
import 'package:fixo/features/auth/domain/entities/app_user.dart';
import 'package:fixo/features/auth/presentation/providers/auth_session.dart';
import 'package:fixo/features/incidents/data/datasources/evidence_storage_data_source.dart';
import 'package:fixo/features/incidents/domain/entities/evidence_file.dart';
import 'package:fixo/features/incidents/domain/entities/incident.dart';
import 'package:fixo/features/technician/data/models/solution_plan.dart';
import 'package:fixo/features/technician/data/models/start_attention_plan.dart';
import 'package:fixo/features/technician/data/repositories/assigned_incident_repository_impl.dart';
import 'package:fixo/features/technician/domain/entities/assigned_incident.dart';
import 'package:fixo/features/technician/domain/usecases/register_solution.dart';
import 'package:fixo/features/technician/domain/usecases/watch_resolved_incidents.dart';
import 'package:fixo/features/technician/presentation/providers/assigned_incident_detail_view_model.dart';
import 'package:fixo/features/technician/presentation/providers/resolved_incidents_view_model.dart';
import 'package:fixo/features/technician/presentation/providers/solution_form_view_model.dart';
import 'package:fixo/features/technician/presentation/screens/register_solution_screen.dart';
import 'package:fixo/features/technician/presentation/screens/technician_history_screen.dart';
import 'package:fixo/features/technician/presentation/screens/technician_incident_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/fakes.dart';
import '../incidents/fakes.dart' as incidents;
import 'assigned_incidents_fakes.dart';

/// HU-3.6 Registrar la solución y evidencias de una incidencia.
void main() {
  _registerSolutionData();
  _registerSolution();
}

/// HU-3.6 Registrar la solución y evidencias de una incidencia: reglas,
/// datos y consulta.
void _registerSolutionData() {
  const solution = 'Se cambió el empaque de la llave del baño.';

  test('PU-546 la descripción de la solución es obligatoria', () {
    expect(
      Validators.solutionDescription('  '),
      'Describe la solución aplicada',
    );
    expect(
      Validators.solutionDescription('Listo'),
      'La descripción debe tener al menos 10 caracteres',
    );
    expect(
      Validators.solutionDescription('a' * 501),
      'La descripción no debe pasar de 500 caracteres',
    );
    expect(Validators.solutionDescription(solution), isNull);
  });

  test('PU-547 solo el técnico asignado registra la solución de una '
      'incidencia En proceso', () {
    void validate({
      String status = 'en_proceso',
      String? assignedTo = technicianId,
      String account = 'activa',
    }) => SolutionPlan.validate(
      incident: {'estado': status, 'tecnicoId': assignedTo},
      technician: {'rol': 'tecnico', 'estadoCuenta': account},
      technicianId: technicianId,
      now: DateTime(2026, 11, 9),
    );

    expect(validate, returnsNormally);
    expect(
      () => validate(assignedTo: 'otro-tecnico'),
      throwsA(isA<NotAssignedToTechnicianException>()),
    );
    expect(
      () => validate(account: 'deshabilitada'),
      throwsA(isA<TechnicianCannotAttendException>()),
    );
    expect(
      () => validate(status: 'resuelta'),
      throwsA(isA<SolutionAlreadyRegisteredException>()),
    );
    expect(
      () => validate(status: 'asignada'),
      throwsA(isA<AttentionNotStartedException>()),
    );
    for (final status in ['pendiente', 'rechazada']) {
      expect(
        () => validate(status: status),
        throwsA(isA<SolutionNotAvailableException>()),
      );
    }

    // Solo una vez: con la solución registrada ya no se puede registrar otra.
    expect(
      () => SolutionPlan.validate(
        incident: {
          'estado': 'en_proceso',
          'tecnicoId': technicianId,
          'solucion': solution,
        },
        technician: {'rol': 'tecnico', 'estadoCuenta': 'activa'},
        technicianId: technicianId,
        now: DateTime(2026, 11, 9),
      ),
      throwsA(isA<SolutionAlreadyRegisteredException>()),
    );

    // La incidencia sigue En proceso hasta que se finaliza (HU-3.7).
    final update = SolutionPlan.incidentUpdate(
      solution: '  $solution ',
      evidenceUrls: const ['https://cdn/1.jpg'],
    );
    expect(update.containsKey('estado'), isFalse);
    expect(update['solucion'], solution);
    expect(update['evidenciasDespues'], ['https://cdn/1.jpg']);
    expect(update['fechaSolucion'], isA<FieldValue>());
  });

  group('repositorio', () {
    late FakeAssignedIncidentRemoteDataSource remote;

    setUp(() => remote = FakeAssignedIncidentRemoteDataSource());

    test('PU-548 sube las evidencias y después guarda la solución', () async {
      final repository = AssignedIncidentRepositoryImpl(
        remote: remote,
        storage: incidents.FakeEvidenceStorage(),
      );
      await repository.registerSolution(
        incidentId: 'inc-1',
        technicianId: technicianId,
        solution: solution,
        evidence: const [incidents.photo, incidents.video],
      );
      expect(remote.solutions.single.solution, solution);
      expect(remote.solutions.single.evidenceUrls, [
        'https://storage/inc-1/despues/1.jpg',
        'https://storage/inc-1/despues/2.mp4',
      ]);

      // Si las evidencias no se suben, la incidencia no se resuelve.
      for (final (error, failure) in [
        (const EvidenceUploadException(network: true), IncidentFailure.offline),
        (const EvidenceUploadException(), IncidentFailure.evidenceUpload),
      ]) {
        final failing = AssignedIncidentRepositoryImpl(
          remote: remote,
          storage: incidents.FakeEvidenceStorage(error: error),
        );
        await expectLater(
          failing.registerSolution(
            incidentId: 'inc-2',
            technicianId: technicianId,
            solution: solution,
            evidence: const [incidents.photo],
          ),
          throwsA(failure),
        );
      }
      expect(remote.solutions, hasLength(1));

      for (final (error, failure) in <(Object, IncidentFailure)>[
        (
          const SolutionAlreadyRegisteredException(),
          IncidentFailure.solutionAlreadyRegistered,
        ),
        (
          const AttentionNotStartedException(),
          IncidentFailure.attentionNotStarted,
        ),
        (
          const SolutionNotAvailableException(),
          IncidentFailure.solutionNotAvailable,
        ),
        (
          const NotAssignedToTechnicianException(),
          IncidentFailure.notAssignedToYou,
        ),
      ]) {
        remote.solutionError = error;
        await expectLater(
          repository.registerSolution(
            incidentId: 'inc-1',
            technicianId: technicianId,
            solution: solution,
            evidence: const [incidents.photo],
          ),
          throwsA(failure),
        );
      }
    });
  });

  test('PU-549 valida los datos y evidencias obligatorias antes de '
      'subirlas', () async {
    final repository = FakeAssignedIncidentRepository();
    final register = RegisterSolution(repository);
    Future<void> call({
      AppUser? technician,
      String text = solution,
      bool withEvidence = true,
    }) => register(
      technician: technician ?? TestUsers.technician,
      incidentId: 'inc-1',
      solution: text,
      evidence: withEvidence ? const [incidents.photo] : const [],
    );

    await expectLater(
      call(technician: TestUsers.resident()),
      throwsA(IncidentFailure.assignedAccessDenied),
    );
    await expectLater(
      call(text: 'Listo'),
      throwsA(
        isA<SolutionIncompleteException>().having(
          (e) => e.message,
          'message',
          'La descripción debe tener al menos 10 caracteres',
        ),
      ),
    );
    await expectLater(
      call(withEvidence: false),
      throwsA(
        isA<SolutionIncompleteException>().having(
          (e) => e.message,
          'message',
          RegisterSolution.missingEvidenceMessage,
        ),
      ),
    );
    expect(repository.solutions, isEmpty);

    await call(text: '  $solution  ');
    expect(repository.solutions.single.solution, solution);
    expect(repository.solutions.single.technicianId, technicianId);
  });

  test('PU-550 el historial del técnico muestra sus incidencias '
      'resueltas', () async {
    final repository = FakeAssignedIncidentRepository();
    final next = WatchResolvedIncidents(repository)(
      technician: TestUsers.technician,
    ).first;

    const resolved = IncidentStatus.resolved;
    repository.listController.add([
      assignedItem(assignedIncident(1, status: resolved).resolvedOn(9)),
      assignedItem(assignedIncident(2, status: resolved).resolvedOn(12)),
      assignedItem(assignedIncident(3, status: IncidentStatus.inProgress)),
      assignedItem(
        assignedIncident(
          4,
          status: resolved,
          technician: 'otro-tecnico',
        ).resolvedOn(10),
      ),
    ]);
    expect((await next).map((i) => i.incident.folio), [2, 1]);
  });
}

/// HU-3.6 Registrar la solución y evidencias de una incidencia: formulario,
/// vista previa, guardado y consulta.
void _registerSolution() {
  const solution = 'Se cambió el empaque de la llave del baño.';
  final resolvedAt = DateTime(2026, 11, 9, 12, 30);

  final inProgress = assignedItem(
    assignedIncident(1, status: IncidentStatus.inProgress),
  );

  late AuthSession session;
  late FakeAssignedIncidentRepository repository;

  setUp(() {
    session = AuthSession.withRepository(FakeAuthRepository())
      ..start(TestUsers.technician);
    repository = FakeAssignedIncidentRepository();
  });

  SolutionFormViewModel formViewModel(
    AssignedIncident item, {
    List<EvidenceFile> photos = const [incidents.photo],
  }) {
    final viewModel = SolutionFormViewModel(
      item: item,
      session: session,
      repository: repository,
      picker: incidents.FakeEvidencePicker(
        photos: photos,
        video: incidents.video,
      ),
    );
    addTearDown(viewModel.dispose);
    return viewModel;
  }

  group('ViewModel', () {
    test('PU-551 agrega y quita evidencias con los mismos límites del '
        'residente', () async {
      final heavy = EvidenceFile(
        path: '/fotos/pesada.jpg',
        isVideo: false,
        sizeBytes: SolutionFormViewModel.maxPhotoBytes + 1,
      );
      final vm = formViewModel(
        inProgress,
        photos: [incidents.photo, incidents.photo, incidents.photo, heavy],
      );

      await vm.addPhotos(fromCamera: false);
      expect(vm.evidence, hasLength(3));
      expect(
        vm.evidenceMessage,
        'Las fotos pueden pesar hasta 10 MB y los videos hasta 50 MB.',
      );

      await vm.addVideo(fromCamera: true);
      await vm.addPhotos(fromCamera: true);
      expect(vm.evidence, hasLength(SolutionFormViewModel.maxEvidence));
      expect(vm.evidenceMessage, 'Solo puedes adjuntar hasta 5 evidencias.');
      expect(vm.canAddEvidence, isFalse);

      vm.removeEvidence(vm.evidence.first);
      expect(vm.evidence, hasLength(4));
      expect(vm.evidenceMessage, isNull);
    });

    test('PU-552 solo se registra la solución de una incidencia propia En '
        'proceso', () {
      expect(formViewModel(inProgress).statusError, isNull);
      for (final (status, failure) in [
        (IncidentStatus.assigned, IncidentFailure.attentionNotStarted),
        (IncidentStatus.resolved, IncidentFailure.solutionAlreadyRegistered),
        (IncidentStatus.rejected, IncidentFailure.solutionNotAvailable),
      ]) {
        expect(
          formViewModel(assignedItem(assignedIncident(1, status: status)))
              .statusError,
          failure,
        );
      }
      expect(
        formViewModel(
          assignedItem(
            assignedIncident(
              1,
              status: IncidentStatus.inProgress,
              technician: 'otro-tecnico',
            ),
          ),
        ).statusError,
        IncidentFailure.notAssignedToYou,
      );
    });
  });

  group('formulario', () {
    Future<SolutionFormViewModel> pumpForm(
      WidgetTester tester, {
      AssignedIncident? item,
    }) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final vm = formViewModel(item ?? inProgress);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        RegisterSolutionScreen(item: vm.item, viewModel: vm),
                  ),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      return vm;
    }

    testWidgets('PU-553 valida la descripción y las evidencias antes de la '
        'vista previa', (tester) async {
      final vm = await pumpForm(tester);
      expect(find.text('Registrar solución'), findsOneWidget);
      expect(find.text('INC-0001'), findsOneWidget);

      await tester.tap(find.byKey(const Key('solution.review')));
      await tester.pumpAndSettle();
      expect(find.text('Describe la solución aplicada'), findsOneWidget);
      expect(
        find.text(SolutionFormViewModel.missingEvidenceMessage),
        findsOneWidget,
      );
      expect(find.byKey(const Key('solution.reviewView')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('solution.description')),
        solution,
      );
      await vm.addPhotos(fromCamera: false);
      await tester.pumpAndSettle();
      expect(
        find.text(SolutionFormViewModel.missingEvidenceMessage),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('solution.review')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('solution.reviewView')), findsOneWidget);
      expect(find.text(solution), findsOneWidget);
      expect(find.text('EVIDENCIAS DEL TRABAJO (1)'), findsOneWidget);

      // Al corregir se conserva lo que se escribió.
      await tester.tap(find.byKey(const Key('solution.edit')));
      await tester.pumpAndSettle();
      expect(find.text(solution), findsOneWidget);
      expect(find.byKey(const Key('solution.reviewView')), findsNothing);
    });

    testWidgets('PU-554 guarda la solución y vuelve al detalle', (
      tester,
    ) async {
      final vm = await pumpForm(tester);
      await tester.enterText(
        find.byKey(const Key('solution.description')),
        solution,
      );
      await vm.addPhotos(fromCamera: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('solution.review')));
      await tester.pumpAndSettle();

      // Primero falla y se queda en la vista previa.
      repository.solutionError = IncidentFailure.offline;
      await tester.tap(find.byKey(const Key('solution.save')));
      await tester.pumpAndSettle();
      expect(find.text(IncidentFailure.offline.message), findsOneWidget);
      expect(find.byKey(const Key('solution.reviewView')), findsOneWidget);

      repository
        ..solutionError = null
        ..solutionGate = Completer<void>();
      await tester.tap(find.byKey(const Key('solution.save')));
      await tester.pump();
      expect(find.text('Guardando…'), findsOneWidget);

      repository.solutionGate!.complete();
      await tester.pumpAndSettle();
      expect(repository.solutions.single.incidentId, 'inc-1');
      expect(repository.solutions.single.solution, solution);
      expect(repository.solutions.single.evidence, [incidents.photo]);
      expect(
        find.text(
          'Registraste la solución de INC-0001. Ya puedes finalizar la '
          'incidencia.',
        ),
        findsOneWidget,
      );
      expect(find.byType(RegisterSolutionScreen), findsNothing);
    });

    testWidgets('PU-555 no muestra el formulario si la incidencia no está En '
        'proceso', (tester) async {
      await pumpForm(tester, item: assignedItem(assignedIncident(1)));
      expect(
        find.text(IncidentFailure.attentionNotStarted.message),
        findsOneWidget,
      );
      expect(find.byKey(const Key('solution.description')), findsNothing);
    });
  });

  group('consulta', () {
    final resolved = assignedItem(
      assignedIncident(
        1,
        status: IncidentStatus.resolved,
      ).withSolution(resolvedAt),
    );

    testWidgets('PU-556 el detalle ofrece Registrar solución En proceso y '
        'muestra la solución al resolverse', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final opened = <Object?>[];
      final detail = AssignedIncidentDetailViewModel(
        incidentId: 'inc-1',
        session: session,
        repository: repository,
      );
      addTearDown(detail.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: TechnicianIncidentDetailScreen(
            incidentId: 'inc-1',
            viewModel: detail,
          ),
          onGenerateRoute: (settings) {
            expect(settings.name, RouteNames.technicianRegisterSolution);
            opened.add(settings.arguments);
            return MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Formulario')),
            );
          },
        ),
      );

      repository.detailController.add(inProgress);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail.startAttention')), findsNothing);
      await tester.tap(find.byKey(const Key('detail.registerSolution')));
      await tester.pumpAndSettle();
      expect(opened, [inProgress]);

      Navigator.of(tester.element(find.text('Formulario'))).pop();
      repository.detailController.add(resolved);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail.registerSolution')), findsNothing);
      expect(find.text('Se cambió el empaque.'), findsOneWidget);
      expect(find.text(DateFormats.dateTime(resolvedAt)), findsOneWidget);
      expect(find.text('EVIDENCIAS DEL TRABAJO'), findsOneWidget);
      expect(
        find.text('1 foto · Toca una para verla completa.'),
        findsOneWidget,
      );
    });

    testWidgets('PU-557 el historial del técnico muestra sus incidencias '
        'resueltas', (tester) async {
      final viewModel = ResolvedIncidentsViewModel(
        session: session,
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: TechnicianHistoryScreen(viewModel: viewModel),
        ),
      );

      repository.listController.add([inProgress]);
      await tester.pumpAndSettle();
      expect(
        find.text(ResolvedIncidentsViewModel.noIncidentsMessage),
        findsOneWidget,
      );

      repository.listController.add([inProgress, resolved]);
      await tester.pumpAndSettle();
      expect(find.text('Fuga 1'), findsOneWidget);
      expect(
        find.text('Resuelta el ${DateFormats.dateTime(resolvedAt)}'),
        findsOneWidget,
      );
    });
  });
}

extension on Incident {
  /// La misma incidencia resuelta el [day] de noviembre de 2026.
  Incident resolvedOn(int day) => Incident(
    id: id,
    folio: folio,
    title: title,
    type: type,
    description: description,
    housingId: housingId,
    createdBy: createdBy,
    status: status,
    // Con this: `technicianId` solo es la constante del técnico de prueba.
    technicianId: this.technicianId,
    createdAt: createdAt,
    resolvedAt: DateTime(2026, 11, day),
    solution: 'Se cambió el empaque.',
  );
}

extension on Incident {
  /// La misma incidencia con la solución registrada el [date].
  Incident withSolution(DateTime date) => Incident(
    id: id,
    folio: folio,
    title: title,
    type: type,
    description: description,
    housingId: housingId,
    createdBy: createdBy,
    status: status,
    // Con this: `technicianId` solo es la constante del técnico de prueba.
    technicianId: this.technicianId,
    createdAt: createdAt,
    solution: 'Se cambió el empaque.',
    evidenceAfter: const ['https://res.cloudinary.com/fixo/image/upload/1.jpg'],
    resolvedAt: date,
  );
}
