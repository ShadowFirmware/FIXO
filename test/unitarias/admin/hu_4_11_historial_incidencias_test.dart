import 'package:firebase_core/firebase_core.dart';
import 'package:fixo/core/errors/incident_failure.dart';
import 'package:fixo/core/theme/app_theme.dart';
import 'package:fixo/features/admin/data/datasources/history_pdf_exporter.dart';
import 'package:fixo/features/admin/data/models/history_report.dart';
import 'package:fixo/features/admin/data/repositories/incident_admin_repository_impl.dart';
import 'package:fixo/features/admin/domain/entities/admin_history_filter.dart';
import 'package:fixo/features/admin/presentation/providers/admin_incident_history_view_model.dart';
import 'package:fixo/features/admin/presentation/screens/admin_incident_history_screen.dart';
import 'package:fixo/features/incidents/domain/entities/incident.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'admin_history_fakes.dart';
import 'pending_incidents_fakes.dart';

/// HU-4.11 Consultar historial de incidencias.
void main() {
  _adminHistoryData();
  _adminIncidentHistory();
}

/// HU-4.11 Consultar historial de incidencias: datos, filtros y reporte.
void _adminHistoryData() {
  group('repositorio', () {
    late FakeIncidentAdminRemoteDataSource remote;
    late IncidentAdminRepositoryImpl repository;

    setUp(() {
      remote = FakeIncidentAdminRemoteDataSource()
        ..userNames = {'res-ana': 'Ana López', 'tec-1': 'José Pérez'}
        ..housingLabels = {'viv-4b': 'Torre A – 4B'};
      repository = IncidentAdminRepositoryImpl(remote: remote);
    });

    test('PU-462 obtiene incidencias de todos los estados, de la más '
        'reciente a la más antigua, con los nombres', () async {
      final next = repository.watchHistory().first;
      remote.allController.add([
        historyIncident(1, createdAt: DateTime(2026, 10, 1)),
        historyIncident(
          2,
          status: IncidentStatus.resolved,
          technicianId: 'tec-1',
          createdAt: DateTime(2026, 10, 3),
        ),
        historyIncident(3, status: IncidentStatus.rejected),
        historyIncident(
          4,
          status: IncidentStatus.assigned,
          technicianId: 'tec-borrado',
          createdAt: DateTime(2026, 10, 2),
        ),
        historyIncident(5, status: IncidentStatus.inProgress),
      ]);
      final list = await next;

      // Las recién creadas (sin fecha del servidor) van primero.
      expect(list.map((r) => r.incident.folio), [5, 3, 2, 4, 1]);
      expect(list.map((r) => r.incident.status).toSet(), {
        ...IncidentStatus.values,
      });
      final resolved = list[2];
      expect(resolved.housingLabel, 'Torre A – 4B');
      expect(resolved.reporterName, 'Ana López');
      expect(resolved.technicianName, 'José Pérez');
      expect(list[3].technicianName, 'Sin registrar');
      expect(list[4].technicianName, isNull);
    });

    test('PU-463 los errores de Firestore se traducen', () async {
      for (final (code, failure) in [
        ('permission-denied', IncidentFailure.adminHistoryAccessDenied),
        ('unavailable', IncidentFailure.offline),
        ('internal', IncidentFailure.historyLoadFailed),
      ]) {
        final error = repository.watchHistory().first;
        remote.allController.addError(
          FirebaseException(plugin: 'cloud_firestore', code: code),
        );
        await expectLater(error, throwsA(failure));
      }
    });
  });

  group('filtros', () {
    final water = historyRecord(
      historyIncident(
        1,
        status: IncidentStatus.resolved,
        technicianId: 'tec-1',
        createdAt: DateTime(2026, 10, 1, 8),
      ),
    );
    final light = historyRecord(
      historyIncident(
        2,
        type: IncidentType.electricity,
        technicianId: 'tec-2',
        housingId: 'viv-1a',
        createdAt: DateTime(2026, 10, 15, 23, 59),
      ),
    );
    final noDate = historyRecord(historyIncident(3));
    final all = [water, light, noDate];

    List<int> folios(AdminHistoryFilter filter) =>
        filter.apply(all).map((r) => r.incident.folio).toList();

    test('PU-464 filtra por estado, tipo, técnico y departamento, y se '
        'pueden combinar y quitar', () {
      expect(folios(AdminHistoryFilter.none), [1, 2, 3]);
      expect(
        folios(const AdminHistoryFilter(status: IncidentStatus.resolved)),
        [1],
      );
      expect(folios(const AdminHistoryFilter(type: IncidentType.electricity)), [
        2,
      ]);
      expect(folios(const AdminHistoryFilter(technicianId: 'tec-1')), [1]);
      expect(folios(const AdminHistoryFilter(housingId: 'viv-1a')), [2]);

      const combined = AdminHistoryFilter(
        type: IncidentType.water,
        housingId: 'viv-4b',
      );
      expect(folios(combined), [1, 3]);
      expect(combined.activeCount, 2);
      expect(folios(combined.copyWith(status: () => IncidentStatus.pending)), [
        3,
      ]);
      expect(combined.copyWith(type: () => null).type, isNull);
      expect(combined.copyWith(type: () => null).housingId, 'viv-4b');
    });

    test('PU-465 el rango de fechas incluye ambos días completos', () {
      expect(
        folios(
          AdminHistoryFilter(
            from: DateTime(2026, 10, 1),
            to: DateTime(2026, 10, 15),
          ),
        ),
        [1, 2],
      );
      expect(folios(AdminHistoryFilter(from: DateTime(2026, 10, 2))), [2]);
      expect(folios(AdminHistoryFilter(to: DateTime(2026, 10, 14))), [1]);
      // Sin fecha de creación no entra en ningún rango.
      expect(folios(AdminHistoryFilter(from: DateTime(2020))), [1, 2]);
      expect(AdminHistoryFilter(from: DateTime(2026)).activeCount, 1);

      expect(
        AdminHistoryFilter.validateDateRange(
          DateTime(2026, 10, 2),
          DateTime(2026, 10, 1),
        ),
        'La fecha final no puede ser anterior a la inicial',
      );
      expect(
        AdminHistoryFilter.validateDateRange(
          DateTime(2026, 10, 1, 18),
          DateTime(2026, 10, 1),
        ),
        isNull,
      );
    });
  });

  group('reporte PDF', () {
    final resolved = historyRecord(
      historyIncident(
        7,
        status: IncidentStatus.resolved,
        createdAt: DateTime(2026, 10, 1),
        resolvedAt: DateTime(2026, 10, 3),
        before: const ['a.jpg', 'b.jpg'],
        after: const ['c.jpg'],
      ),
      technicianName: 'José Pérez',
    );

    test('PU-466 cada fila tiene todos los datos de la incidencia', () {
      expect(HistoryReport.headers, hasLength(11));
      expect(HistoryReport.row(resolved), [
        'INC-0007',
        'Incidencia 7',
        'Agua',
        'Resuelta',
        'Detalles de la incidencia 7',
        'Antes: 2 · Después: 1',
        'Torre A – 4B',
        'Ana López',
        'José Pérez',
        '1 oct 2026',
        '3 oct 2026',
      ]);

      final pending = HistoryReport.row(
        historyRecord(historyIncident(8, description: 'x' * 300)),
      );
      expect(pending[4], hasLength(HistoryReport.maxDetails));
      expect(pending[4], endsWith('…'));
      expect(pending[8], 'Sin asignar');
      expect(pending[9], '-');
    });

    test('PU-467 el reporte indica los filtros, la fecha y el nombre del '
        'archivo', () {
      expect(HistoryReport.filterLines(AdminHistoryFilter.none), [
        'Filtros: ninguno (todas las incidencias)',
      ]);
      expect(
        HistoryReport.filterLines(
          AdminHistoryFilter(
            status: IncidentStatus.resolved,
            type: IncidentType.water,
            technicianId: 'tec-1',
            housingId: 'viv-4b',
            from: DateTime(2026, 10, 1),
          ),
          technicianName: 'José Pérez',
          housingLabel: 'Torre A – 4B',
        ),
        [
          'Estado: Resuelta',
          'Tipo: Agua',
          'Técnico: José Pérez',
          'Departamento: Torre A – 4B',
          'Fecha de creación: 1 oct 2026 – hoy',
        ],
      );
      expect(
        HistoryReport.generatedLine(DateTime(2026, 11, 2, 16, 5), 1),
        'Generado el 2 de noviembre de 2026, 4:05 p. m. · 1 incidencia',
      );
      expect(
        HistoryReport.fileName(DateTime(2026, 11, 2)),
        'historial-incidencias-2026-11-02.pdf',
      );
    });

    test('PU-468 genera un PDF válido aunque el texto tenga caracteres '
        'especiales', () async {
      expect(
        HistoryReport.pdfSafe('Torre A – 4B “ñ” … 🚿'),
        'Torre A - 4B "ñ" ... ?',
      );

      final bytes = await const HistoryPdfExporter().build(
        records: [resolved],
        filterLines: HistoryReport.filterLines(AdminHistoryFilter.none),
        generatedAt: DateTime(2026, 11, 2),
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });
}

/// HU-4.11 Consultar historial de incidencias: ViewModel e interfaz.
void _adminIncidentHistory() {
  final records = [
    historyRecord(
      historyIncident(
        3,
        status: IncidentStatus.rejected,
        type: IncidentType.structure,
        housingId: 'viv-1a',
        rejectionComment: 'Es del área común',
        createdAt: DateTime(2026, 10, 20),
      ),
      housingLabel: 'Torre B – 1A',
    ),
    historyRecord(
      historyIncident(
        2,
        status: IncidentStatus.resolved,
        technicianId: 'tec-2',
        solution: 'Se cambió la llave de paso',
        createdAt: DateTime(2026, 10, 10),
        resolvedAt: DateTime(2026, 10, 11, 12),
        before: const ['https://res.cloudinary.com/x/image/upload/a.jpg'],
        after: const ['https://res.cloudinary.com/x/image/upload/b.jpg'],
      ),
      technicianName: 'Luis Ramos',
    ),
    historyRecord(
      historyIncident(
        1,
        status: IncidentStatus.assigned,
        technicianId: 'tec-1',
        createdAt: DateTime(2026, 10, 1),
      ),
      technicianName: 'José Pérez',
    ),
  ];

  late FakeIncidentAdminRepository repository;
  late FakeHistoryPdfExporter exporter;
  late AdminIncidentHistoryViewModel viewModel;

  setUp(() {
    repository = FakeIncidentAdminRepository();
    exporter = FakeHistoryPdfExporter();
    viewModel = AdminIncidentHistoryViewModel(
      repository: repository,
      exporter: exporter,
      clock: () => DateTime(2026, 11, 2, 16, 5),
    );
  });

  tearDown(() => viewModel.dispose());

  Future<void> load() async {
    viewModel.start();
    repository.historyController.add(records);
    await pumpEventQueue();
  }

  List<int> folios() => viewModel.results.map((r) => r.incident.folio).toList();

  test('PU-469 carga el historial, cuenta por estado e informa los '
      'errores', () async {
    expect(viewModel.state, AdminHistoryState.loading);
    await load();

    expect(viewModel.state, AdminHistoryState.loaded);
    expect(folios(), [3, 2, 1]);
    expect(viewModel.statusCounts, {
      IncidentStatus.pending: 0,
      IncidentStatus.assigned: 1,
      IncidentStatus.inProgress: 0,
      IncidentStatus.resolved: 1,
      IncidentStatus.rejected: 1,
    });
    expect(viewModel.emptyMessage, isNull);

    repository.historyController.add(const []);
    await pumpEventQueue();
    expect(
      viewModel.emptyMessage,
      AdminIncidentHistoryViewModel.noIncidentsMessage,
    );

    repository.historyController.addError(
      IncidentFailure.adminHistoryAccessDenied,
    );
    await pumpEventQueue();
    expect(viewModel.state, AdminHistoryState.error);
    expect(
      viewModel.errorMessage,
      IncidentFailure.adminHistoryAccessDenied.message,
    );
  });

  test('PU-470 ofrece los técnicos y departamentos con incidencias y aplica '
      'los filtros', () async {
    await load();

    expect(viewModel.technicianOptions, [
      ('tec-1', 'José Pérez'),
      ('tec-2', 'Luis Ramos'),
    ]);
    expect(viewModel.housingOptions, [
      ('viv-4b', 'Torre A – 4B'),
      ('viv-1a', 'Torre B – 1A'),
    ]);

    viewModel.setTechnician('tec-2');
    expect(folios(), [2]);
    viewModel.setHousing('viv-1a');
    expect(folios(), isEmpty);
    expect(
      viewModel.emptyMessage,
      AdminIncidentHistoryViewModel.noResultsMessage,
    );

    viewModel.clearFilters();
    viewModel.setType(IncidentType.structure);
    expect(folios(), [3]);
    viewModel.setStatus(IncidentStatus.resolved);
    expect(folios(), isEmpty);
    viewModel.setType(null);
    expect(folios(), [2]);

    viewModel.clearFilters();
    expect(
      viewModel.setDateRange(
        from: DateTime(2026, 10, 5),
        to: DateTime(2026, 10, 1),
      ),
      isNotNull,
    );
    expect(viewModel.filter.hasDateRange, isFalse);
    expect(
      viewModel.setDateRange(
        from: DateTime(2026, 10, 5),
        to: DateTime(2026, 10, 20),
      ),
      isNull,
    );
    expect(folios(), [3, 2]);
  });

  test('PU-471 exporta a PDF lo que se muestra, con los filtros', () async {
    await load();
    viewModel.setTechnician('tec-1');

    expect(await viewModel.exportPdf(), isNull);
    expect(exporter.records!.map((r) => r.incident.folio), [1]);
    expect(exporter.filterLines, ['Técnico: José Pérez']);
    expect(exporter.generatedAt, DateTime(2026, 11, 2, 16, 5));
    expect(exporter.sharedFileName, 'historial-incidencias-2026-11-02.pdf');
    expect(viewModel.isExporting, isFalse);

    viewModel.setStatus(IncidentStatus.pending);
    expect(
      await viewModel.exportPdf(),
      AdminIncidentHistoryViewModel.exportEmptyMessage,
    );

    viewModel.clearFilters();
    exporter.error = Exception('sin memoria');
    expect(
      await viewModel.exportPdf(),
      AdminIncidentHistoryViewModel.exportFailedMessage,
    );
    expect(viewModel.isExporting, isFalse);
  });

  group('pantalla', () {
    Future<void> pumpScreen(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: AdminIncidentHistoryScreen(viewModel: viewModel),
        ),
      );
      repository.historyController.add(records);
      await tester.pumpAndSettle();
    }

    Future<void> tapStatus(WidgetTester tester, String status) async {
      final chip = find.byKey(Key('history.status.$status'));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    testWidgets('PU-472 en el teléfono muestra tarjetas con los datos y '
        'filtra por estado y técnico', (tester) async {
      await pumpScreen(tester, const Size(800, 1600));

      expect(find.text('Todas (3)'), findsOneWidget);
      expect(find.text('Resuelta (1)'), findsOneWidget);
      expect(find.text('3 incidencias'), findsOneWidget);
      expect(find.text('José Pérez'), findsOneWidget);
      expect(find.text('Sin asignar'), findsOneWidget);
      expect(find.text('Antes: 1 · Después: 1'), findsOneWidget);
      expect(
        find.text('Resuelta: 11 de octubre de 2026, 12:00 p. m.'),
        findsOneWidget,
      );

      await tapStatus(tester, 'resuelta');
      await tester.pumpAndSettle();
      expect(find.text('1 de 3 incidencias'), findsOneWidget);
      expect(find.text('Incidencia 2'), findsOneWidget);
      expect(find.text('Incidencia 1'), findsNothing);

      await tester.tap(find.byKey(const Key('history.clearFilters')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history.technician')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('José Pérez').last);
      await tester.pumpAndSettle();
      expect(viewModel.filter.technicianId, 'tec-1');
      expect(find.text('Incidencia 1'), findsOneWidget);
      expect(find.text('Incidencia 2'), findsNothing);
    });

    testWidgets('PU-473 en pantallas anchas muestra la tabla con todas las '
        'columnas', (tester) async {
      await pumpScreen(tester, const Size(1600, 1000));

      for (final header in [
        'No. reporte',
        'Estado',
        'Detalles',
        'Evidencias',
        'Departamento',
        'Reportó',
        'Técnico',
        'Fecha de creación',
        'Fecha de resolución',
      ]) {
        expect(
          find.descendant(
            of: find.byType(DataTable),
            matching: find.text(header),
          ),
          findsOneWidget,
          reason: header,
        );
      }
      expect(find.text('INC-0003'), findsOneWidget);
      expect(find.text('Torre B – 1A'), findsWidgets);
    });

    testWidgets('PU-474 el detalle muestra el rechazo y las evidencias del '
        'residente y del técnico', (tester) async {
      await pumpScreen(tester, const Size(800, 1600));

      await tester.tap(find.text('Incidencia 3'));
      await tester.pumpAndSettle();
      expect(find.text('Motivo del rechazo'), findsOneWidget);
      expect(find.text('Es del área común'), findsOneWidget);
      expect(find.text('El residente no adjuntó evidencias.'), findsOneWidget);
      expect(
        find.text('La incidencia fue rechazada; no hay solución.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('historyDetail.close')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Incidencia 2'));
      await tester.pumpAndSettle();
      expect(find.text('Se cambió la llave de paso'), findsOneWidget);
      expect(find.text('Técnico asignado'), findsOneWidget);
      expect(find.text('Evidencias del residente (antes) · 1'), findsOneWidget);
      expect(find.text('Evidencias del técnico (después) · 1'), findsOneWidget);
    });

    testWidgets('PU-475 el botón exporta lo filtrado y avisa si no hay '
        'nada que exportar', (tester) async {
      await pumpScreen(tester, const Size(800, 1600));

      await tapStatus(tester, 'rechazada');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history.exportPdf')));
      await tester.pumpAndSettle();
      expect(exporter.records!.map((r) => r.incident.folio), [3]);
      expect(exporter.filterLines, ['Estado: Rechazada']);

      await tapStatus(tester, 'pendiente');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history.exportPdf')));
      await tester.pumpAndSettle();
      expect(
        find.text(AdminIncidentHistoryViewModel.exportEmptyMessage),
        findsOneWidget,
      );
    });
  });
}
