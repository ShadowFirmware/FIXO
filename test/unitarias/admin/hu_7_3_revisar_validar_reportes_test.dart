import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fixo/app/routes/route_names.dart';
import 'package:fixo/core/errors/conduct_report_failure.dart';
import 'package:fixo/core/theme/app_theme.dart';
import 'package:fixo/features/admin/data/models/conduct_review_plan.dart';
import 'package:fixo/features/admin/data/repositories/conduct_review_repository_impl.dart';
import 'package:fixo/features/admin/presentation/providers/conduct_review_view_model.dart';
import 'package:fixo/features/admin/presentation/screens/admin_conduct_reports_screen.dart';
import 'package:fixo/features/admin/presentation/widgets/admin_drawer.dart';
import 'package:fixo/features/conduct_reports/data/models/conduct_report_model.dart';
import 'package:fixo/features/conduct_reports/domain/entities/conduct_report.dart';
import 'package:fixo/features/incidents/presentation/widgets/evidence_gallery.dart';
import 'package:fixo/shared/widgets/detail_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'conduct_review_fakes.dart';

/// HU-7.3 Revisar y validar reportes de conducta.
void main() {
  _conductReview();
  _conductReviewScreen();
}

/// HU-7.3 Revisar y validar reportes de conducta: datos, reglas y
/// ViewModel.
void _conductReview() {
  const admin = {'rol': 'admin', 'estadoCuenta': 'activa', 'nombre': 'Ana'};
  const pendingDoc = {'estado': 'pendiente_revision'};

  group('estructura de datos', () {
    test('PU-687 los estados de revisión y sus etiquetas', () {
      expect(ConductReportStatus.values.map((s) => (s.value, s.label)), [
        ('pendiente_revision', 'Pendiente de revisión'),
        ('validado', 'Validado'),
        ('rechazado', 'Rechazado'),
      ]);
      expect(conductReport().isPendingReview, isTrue);
      expect(
        conductReport(status: ConductReportStatus.validated).isPendingReview,
        isFalse,
      );
    });

    test('PU-688 lee los datos de la revisión del documento', () {
      Map<String, dynamic> doc(Map<String, dynamic> extra) => {
        'folio': 4,
        'incidenciaId': 'inc-7',
        'incidenciaFolio': 7,
        'incidenciaTitulo': 'Fuga en baño',
        'reportanteId': 'uid-residente',
        'reportanteNombre': 'María López',
        'reportanteRol': 'residente',
        'reportadoId': 'uid-tec',
        'reportadoNombre': 'Juan Pérez',
        'reportadoRol': 'tecnico',
        'motivo': 'mala_actitud',
        'descripcion': 'Fue grosero.',
        'evidencias': ['https://x/a.jpg'],
        'fechaCreacion': Timestamp.fromDate(DateTime(2026, 11, 20)),
        ...extra,
      };

      final reviewed = ConductReportModel.fromMap(
        'rep-4',
        doc({
          'estado': 'validado',
          'fechaRevision': Timestamp.fromDate(DateTime(2026, 11, 21, 10)),
          'revisadoPorId': 'uid-admin',
          'revisadoPorNombre': 'Ana Admin',
        }),
      );
      expect(reviewed.status, ConductReportStatus.validated);
      expect(reviewed.reportNumber, 'RC-0004');
      expect(reviewed.incidentNumber, 'INC-0007');
      expect(reviewed.reviewedAt, DateTime(2026, 11, 21, 10));
      expect(reviewed.reviewerId, 'uid-admin');
      expect(reviewed.reviewerName, 'Ana Admin');

      // Los reportes de la HU 7.1 y 7.2 aún no tienen revisión.
      final pending = ConductReportModel.fromMap(
        'rep-5',
        doc({'estado': 'pendiente_revision'}),
      );
      expect(pending.reviewedAt, isNull);
      expect(pending.reviewerName, isNull);
      expect(
        () => ConductReportModel.fromMap('x', doc({'estado': 'Validado'})),
        throwsFormatException,
      );
    });
  });

  group('reglas de la revisión', () {
    test('PU-689 un administrador activo valida o rechaza un reporte '
        'pendiente', () {
      for (final decision in [
        ConductReportStatus.validated,
        ConductReportStatus.rejected,
      ]) {
        expect(
          () => ConductReviewPlan.validate(
            report: pendingDoc,
            reviewer: admin,
            decision: decision,
          ),
          returnsNormally,
        );
      }
    });

    test('PU-690 no se revisa sin un administrador activo, sin reporte, '
        'si ya se revisó o con otra decisión', () {
      void expectFailure(
        ConductReportFailure failure, {
        Map<String, dynamic>? report = pendingDoc,
        Map<String, dynamic>? reviewer = admin,
        ConductReportStatus decision = ConductReportStatus.validated,
      }) {
        expect(
          () => ConductReviewPlan.validate(
            report: report,
            reviewer: reviewer,
            decision: decision,
          ),
          throwsA(failure),
        );
      }

      expectFailure(
        ConductReportFailure.invalidDecision,
        decision: ConductReportStatus.pendingReview,
      );
      expectFailure(ConductReportFailure.notAdmin, reviewer: null);
      expectFailure(
        ConductReportFailure.notAdmin,
        reviewer: {'rol': 'residente', 'estadoCuenta': 'activa'},
      );
      expectFailure(
        ConductReportFailure.notAdmin,
        reviewer: {'rol': 'admin', 'estadoCuenta': 'suspendida'},
      );
      expectFailure(ConductReportFailure.reportNotFound, report: null);
      expectFailure(
        ConductReportFailure.alreadyReviewed,
        report: {'estado': 'validado'},
      );
      expectFailure(
        ConductReportFailure.alreadyReviewed,
        report: {'estado': 'rechazado'},
        decision: ConductReportStatus.validated,
      );
    });

    test('PU-691 cambios guardados: estado, fecha y quién revisó, sin '
        'tocar al usuario reportado', () {
      final update = ConductReviewPlan.reportUpdate(
        decision: ConductReportStatus.rejected,
        reviewerId: 'uid-admin',
        reviewerName: 'Ana Admin',
      );

      expect(update['estado'], 'rechazado');
      expect(update['fechaRevision'], isA<FieldValue>());
      expect(update['revisadoPorId'], 'uid-admin');
      expect(update['revisadoPorNombre'], 'Ana Admin');
      // El contador, la conducta y las sanciones son de la HU 7.4.
      expect(update.keys, {
        'estado',
        'fechaRevision',
        'revisadoPorId',
        'revisadoPorNombre',
      });
    });
  });

  group('repositorio', () {
    test('PU-692 entrega los reportes y traduce los errores al cargar', () {
      final remote = FakeConductReviewRemoteDataSource();
      final repository = ConductReviewRepositoryImpl(remote: remote);
      final report = conductReport();

      expect(
        repository.watchAll(),
        emitsInOrder([
          [report],
          emitsError(ConductReportFailure.reportsLoadFailed),
          emitsError(ConductReportFailure.notAdmin),
        ]),
      );
      remote.controller
        ..add([report])
        ..addError(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
        )
        ..addError(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        );
    });

    test(
      'PU-693 guarda la decisión y traduce los errores al revisar',
      () async {
        final remote = FakeConductReviewRemoteDataSource();
        final repository = ConductReviewRepositoryImpl(remote: remote);

        await repository.review(
          reportId: 'rep-1',
          reviewerId: 'uid-admin',
          decision: ConductReportStatus.validated,
        );
        expect(remote.reviews.single, (
          reportId: 'rep-1',
          reviewerId: 'uid-admin',
          decision: ConductReportStatus.validated,
        ));

        Future<void> failWith(
          Object error,
          ConductReportFailure failure,
        ) async {
          remote.reviewError = error;
          await expectLater(
            repository.review(
              reportId: 'rep-1',
              reviewerId: 'uid-admin',
              decision: ConductReportStatus.rejected,
            ),
            throwsA(failure),
          );
        }

        await failWith(
          ConductReportFailure.alreadyReviewed,
          ConductReportFailure.alreadyReviewed,
        );
        await failWith(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          ConductReportFailure.reviewNetwork,
        );
        await failWith(
          FirebaseException(plugin: 'cloud_firestore', code: 'not-found'),
          ConductReportFailure.reportNotFound,
        );
        await failWith(Exception('otro'), ConductReportFailure.reviewFailed);
      },
    );
  });

  group('ViewModel', () {
    late FakeConductReviewRepository repository;
    late ConductReviewViewModel viewModel;

    setUp(() {
      repository = FakeConductReviewRepository();
      viewModel = ConductReviewViewModel(
        repository: repository,
        currentUserId: () => 'uid-admin',
      );
    });

    tearDown(() => viewModel.dispose());

    Future<void> load() async {
      viewModel.start();
      repository.emit();
      await pumpEventQueue();
    }

    test('PU-694 consulta todos los reportes, los cuenta y filtra por '
        'estado', () async {
      expect(viewModel.isLoading, isTrue);
      await load();

      expect(viewModel.isLoading, isFalse);
      expect(viewModel.all.map((r) => r.reportNumber), [
        'RC-0001',
        'RC-0002',
        'RC-0003',
      ]);
      expect(viewModel.countOf(null), 3);
      expect(viewModel.countOf(ConductReportStatus.pendingReview), 1);
      expect(viewModel.countOf(ConductReportStatus.validated), 1);
      expect(viewModel.countOf(ConductReportStatus.rejected), 1);

      viewModel.setStatusFilter(ConductReportStatus.validated);
      expect(viewModel.reports.single.reportNumber, 'RC-0002');
      viewModel.setStatusFilter(null);
      expect(viewModel.reports, hasLength(3));
      expect(viewModel.findById('inc-9_uid-residente')!.folio, 3);
    });

    test('PU-695 muestra el error si no se pueden cargar', () async {
      viewModel.start();
      repository.controller.addError(ConductReportFailure.reportsLoadFailed);
      await pumpEventQueue();

      expect(viewModel.isLoading, isFalse);
      expect(viewModel.all, isEmpty);
      expect(
        viewModel.errorMessage,
        ConductReportFailure.reportsLoadFailed.message,
      );
    });

    test('PU-696 marca un reporte pendiente como Validado', () async {
      await load();

      final ok = await viewModel.validate(viewModel.all.first);
      await pumpEventQueue();

      expect(ok, isTrue);
      expect(repository.reviews.single, (
        reportId: 'inc-7_uid-residente',
        reviewerId: 'uid-admin',
        decision: ConductReportStatus.validated,
      ));
      expect(
        viewModel.successMessage,
        'Reporte RC-0001 marcado como Validado.',
      );
      expect(viewModel.all.first.status, ConductReportStatus.validated);
      expect(viewModel.isSaving, isFalse);
    });

    test('PU-697 marca un reporte pendiente como Rechazado', () async {
      await load();

      final ok = await viewModel.reject(viewModel.all.first);
      await pumpEventQueue();

      expect(ok, isTrue);
      expect(repository.reviews.single.decision, ConductReportStatus.rejected);
      expect(
        viewModel.successMessage,
        'Reporte RC-0001 marcado como Rechazado.',
      );
      expect(viewModel.all.first.status, ConductReportStatus.rejected);
    });

    test('PU-698 un reporte ya revisado no se vuelve a revisar', () async {
      await load();

      final ok = await viewModel.reject(viewModel.all[1]);

      expect(ok, isFalse);
      expect(repository.reviews, isEmpty);
      expect(
        viewModel.errorMessage,
        ConductReportFailure.alreadyReviewed.message,
      );
    });

    test('PU-699 si otro administrador lo revisó antes, se avisa', () async {
      await load();
      final stale = viewModel.all.first;
      // Otro administrador lo valida; a esta sesión aún no le llega.
      repository.reports = [
        conductReport(status: ConductReportStatus.validated),
        ...repository.reports.skip(1),
      ];
      expect(viewModel.all.first.isPendingReview, isTrue);

      final ok = await viewModel.reject(stale);

      expect(ok, isFalse);
      expect(repository.reviews, isEmpty);
      expect(
        viewModel.errorMessage,
        ConductReportFailure.alreadyReviewed.message,
      );
    });

    test('PU-700 sin conexión o sin sesión no se guarda la revisión', () async {
      await load();
      repository.reviewError = ConductReportFailure.reviewNetwork;

      expect(await viewModel.validate(viewModel.all.first), isFalse);
      expect(
        viewModel.errorMessage,
        ConductReportFailure.reviewNetwork.message,
      );
      expect(viewModel.all.first.isPendingReview, isTrue);
      expect(viewModel.isSaving, isFalse);

      final noSession = ConductReviewViewModel(
        repository: FakeConductReviewRepository(),
        currentUserId: () => null,
      );
      addTearDown(noSession.dispose);
      expect(await noSession.validate(conductReport()), isFalse);
      expect(noSession.errorMessage, ConductReportFailure.notAdmin.message);
    });
  });
}

/// HU-7.3 Revisar y validar reportes de conducta: interfaz.
void _conductReviewScreen() {
  late FakeConductReviewRepository repository;
  late ConductReviewViewModel viewModel;

  setUp(() {
    repository = FakeConductReviewRepository();
    viewModel = ConductReviewViewModel(
      repository: repository,
      currentUserId: () => 'uid-admin',
    );
  });

  tearDown(() => viewModel.dispose());

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    String? initialReportId,
    bool emit = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminConductReportsScreen(
          viewModel: viewModel,
          initialReportId: initialReportId,
        ),
      ),
    );
    if (!emit) return tester.pump();
    repository.emit();
    await tester.pumpAndSettle();
  }

  /// Toca un filtro aunque esté fuera de la vista en el teléfono.
  Future<void> tapFilter(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// Botón de confirmación del diálogo.
  Finder dialogButton(String label) => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(ElevatedButton, label),
  );

  Finder card(int folio) =>
      find.byKey(Key('conductReport.${sampleReports()[folio - 1].id}'));

  Finder inCard(int folio, Finder matching) =>
      find.descendant(of: card(folio), matching: matching);

  testWidgets('PU-701 se abre desde el menú y lista los reportes con su '
      'información', (tester) async {
    await pump(tester);

    await tester.tap(find.byTooltip('Menú'));
    await tester.pumpAndSettle();
    final menuItem = tester.widget<ListTile>(
      find.byKey(const Key('adminNav.${RouteNames.adminConductReports}')),
    );
    expect(menuItem.selected, isTrue);
    expect(
      find.descendant(
        of: find.byType(AdminDrawer),
        matching: find.text('Reportes de conducta'),
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(390, 450));
    await tester.pumpAndSettle();

    expect(inCard(1, find.text('RC-0001')), findsOneWidget);
    expect(inCard(1, find.text('Pendiente de revisión')), findsOneWidget);
    expect(inCard(1, find.text('Mala actitud')), findsOneWidget);
    expect(
      inCard(1, find.text('Reportó: María López Hernández (Residente)')),
      findsOneWidget,
    );
    expect(
      inCard(1, find.text('Reportado: Juan Pérez Ramírez (Técnico)')),
      findsOneWidget,
    );
    expect(inCard(1, find.text('INC-0007 · Fuga en baño')), findsOneWidget);
    expect(
      inCard(1, find.text('20 de noviembre de 2026, 4:05 p. m.')),
      findsOneWidget,
    );
    expect(inCard(1, find.text('3 evidencias')), findsOneWidget);
    expect(inCard(1, find.text('Validar')), findsOneWidget);
    expect(inCard(1, find.text('Rechazar')), findsOneWidget);

    await tester.scrollUntilVisible(
      card(3),
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(inCard(2, find.text('Validado')), findsOneWidget);
    expect(inCard(2, find.text('Sin evidencias')), findsOneWidget);
    expect(inCard(3, find.text('Rechazado')), findsOneWidget);
    // Los ya revisados no ofrecen Validar ni Rechazar.
    expect(inCard(2, find.text('Validar')), findsNothing);
    expect(inCard(3, find.text('Rechazar')), findsNothing);
  });

  testWidgets('PU-702 filtra por estado con el número de reportes', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Todos (3)'), findsOneWidget);
    expect(find.text('Pendiente de revisión (1)'), findsOneWidget);
    expect(find.text('Validado (1)'), findsOneWidget);
    expect(find.text('Rechazado (1)'), findsOneWidget);

    await tapFilter(tester, 'Rechazado (1)');
    expect(card(3), findsOneWidget);
    expect(card(1), findsNothing);
    expect(card(2), findsNothing);
  });

  testWidgets('PU-703 avisa si no hay reportes o si no se pudieron cargar', (
    tester,
  ) async {
    repository.reports = [sampleReports().first];
    await pump(tester);

    await tapFilter(tester, 'Validado (0)');
    expect(
      find.text('No hay reportes de conducta con estado Validado'),
      findsOneWidget,
    );

    repository.reports = [];
    repository.emit();
    await tester.pumpAndSettle();
    await tapFilter(tester, 'Todos (0)');
    expect(
      find.text('No hay reportes de conducta registrados'),
      findsOneWidget,
    );
  });

  testWidgets('PU-704 sin conexión muestra el error al cargar', (tester) async {
    await pump(tester, emit: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    repository.controller.addError(Exception('sin conexión'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No se pudieron cargar los reportes de conducta. Inténtalo de nuevo.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('PU-705 el detalle muestra todos los datos y las evidencias', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(inCard(1, find.text('Mala actitud')));
    await tester.pumpAndSettle();

    Finder inHeader(String text) => find.descendant(
      of: find.byType(DetailHeader),
      matching: find.text(text),
    );
    expect(inHeader('RC-0001'), findsOneWidget);
    expect(inHeader('Mala actitud'), findsOneWidget);
    for (final (label, value) in [
      ('Reportado por', 'María López Hernández (Residente)'),
      ('Usuario reportado', 'Juan Pérez Ramírez (Técnico)'),
      ('Incidencia relacionada', 'INC-0007 · Fuga en baño'),
      ('Descripción de lo ocurrido', 'Me habló de forma grosera al terminar.'),
      ('Fecha', '20 de noviembre de 2026, 4:05 p. m.'),
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
      expect(find.text(value), findsWidgets, reason: label);
    }
    await tester.scrollUntilVisible(
      find.byType(EvidenceGallery),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    final gallery = tester.widget<EvidenceGallery>(
      find.byType(EvidenceGallery),
    );
    expect(gallery.urls, hasLength(3));
    expect(EvidenceGallery.isVideo(gallery.urls[1]), isTrue);
    expect(find.byKey(const Key('conductDetail.validate')), findsOneWidget);
    expect(find.byKey(const Key('conductDetail.reject')), findsOneWidget);
  });

  testWidgets('PU-706 valida desde el detalle tras confirmar', (tester) async {
    await pump(tester);

    await tester.tap(inCard(1, find.text('Mala actitud')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('conductDetail.validate')));
    await tester.pumpAndSettle();

    expect(find.text('Validar reporte'), findsOneWidget);
    expect(find.textContaining('contará como antecedente'), findsOneWidget);
    await tester.tap(dialogButton('Validar'));
    await tester.pumpAndSettle();

    expect(repository.reviews.single.decision, ConductReportStatus.validated);
    expect(find.text('Reporte RC-0001 marcado como Validado.'), findsOneWidget);
    expect(inCard(1, find.text('Validado')), findsOneWidget);
    expect(inCard(1, find.text('Validar')), findsNothing);
    expect(find.text('Validado (2)'), findsOneWidget);
  });

  testWidgets('PU-707 rechaza desde la tarjeta; al cancelar no cambia', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(inCard(1, find.text('Rechazar')));
    await tester.pumpAndSettle();
    expect(find.text('Rechazar reporte'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(repository.reviews, isEmpty);
    expect(inCard(1, find.text('Pendiente de revisión')), findsOneWidget);

    await tester.tap(inCard(1, find.text('Rechazar')));
    await tester.pumpAndSettle();
    await tester.tap(dialogButton('Rechazar'));
    await tester.pumpAndSettle();

    expect(repository.reviews.single.decision, ConductReportStatus.rejected);
    expect(
      find.text('Reporte RC-0001 marcado como Rechazado.'),
      findsOneWidget,
    );
    expect(inCard(1, find.text('Rechazado')), findsOneWidget);
  });

  testWidgets('PU-708 un reporte revisado muestra quién y cuándo, sin '
      'Validar ni Rechazar', (tester) async {
    await pump(tester);

    await tester.tap(inCard(2, find.text('Insultos')));
    await tester.pumpAndSettle();

    expect(find.text('Fecha de revisión'), findsOneWidget);
    expect(find.text('21 de noviembre de 2026, 10:00 a. m.'), findsOneWidget);
    expect(find.text('Revisado por'), findsOneWidget);
    expect(find.text('Ana Admin'), findsOneWidget);
    expect(find.text('No se adjuntaron evidencias.'), findsOneWidget);
    expect(find.byKey(const Key('conductDetail.validate')), findsNothing);
    expect(find.byKey(const Key('conductDetail.reject')), findsNothing);
    expect(find.text('Cerrar'), findsOneWidget);
  });

  testWidgets('PU-709 en la web muestra la tabla con las columnas y las '
      'opciones', (tester) async {
    await pump(tester, size: const Size(1600, 1000));

    for (final column in [
      'Identificador',
      'Estado',
      'Reportó',
      'Reportado',
      'Incidencia',
      'Motivo',
      'Descripción',
      'Evidencias',
      'Fecha',
      'Opciones',
    ]) {
      expect(find.text(column), findsOneWidget, reason: column);
    }
    expect(find.text('RC-0001'), findsOneWidget);
    expect(find.text('3 (ver)'), findsNWidgets(2));
    expect(find.text('Sin evidencias'), findsOneWidget);
    // Validar y Rechazar solo en el pendiente; los revisados se pueden ver.
    expect(find.widgetWithText(TextButton, 'Validar'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Rechazar'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Ver'), findsNWidgets(2));
  });

  testWidgets('PU-710 al abrirse desde el aviso muestra el detalle del '
      'reporte', (tester) async {
    await pump(tester, initialReportId: 'inc-9_uid-residente');
    expect(find.byType(DetailHeader), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DetailHeader),
        matching: find.text('RC-0003'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailHeader), findsNothing);
  });

  testWidgets('PU-711 si el reporte del aviso ya no existe, se avisa', (
    tester,
  ) async {
    await pump(tester, initialReportId: 'no-existe');

    expect(find.text('El reporte de conducta ya no existe.'), findsOneWidget);
  });
}
