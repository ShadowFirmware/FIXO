import 'package:fixo/core/theme/app_colors.dart';
import 'package:fixo/core/theme/app_theme.dart';
import 'package:fixo/core/utils/next_change.dart';
import 'package:fixo/features/auth/presentation/providers/auth_session.dart';
import 'package:fixo/features/incidents/domain/entities/incident.dart';
import 'package:fixo/features/notifications/presentation/providers/notifications_view_model.dart';
import 'package:fixo/features/notifications/presentation/screens/notifications_screen.dart';
import 'package:fixo/features/resident/presentation/providers/incident_history_view_model.dart';
import 'package:fixo/features/resident/presentation/providers/register_incident_view_model.dart';
import 'package:fixo/features/resident/presentation/screens/register_incident_screen.dart';
import 'package:fixo/features/technician/presentation/providers/assigned_incidents_view_model.dart';
import 'package:fixo/shared/widgets/adaptive_form.dart';
import 'package:fixo/shared/widgets/chip_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/fakes.dart';
import '../incidents/fakes.dart';
import '../notifications/notification_fakes.dart';
import '../resident/housing_fakes.dart';
import '../technician/assigned_incidents_fakes.dart';

/// Mejoras generales de la interfaz.
/// Mejoras de la interfaz que comparten todas las secciones: filtros
/// legibles, formularios adaptados al dispositivo y avisos de datos que
/// faltan.
void main() {
  _pullToRefresh();

  testWidgets('PU-593 el filtro sin seleccionar tiene texto e ícono negros y '
      'el seleccionado, blancos sobre el fondo azul', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Row(
            children: [
              ChoiceChip(
                avatar: const ChipIcon(
                  Icons.water_drop_outlined,
                  selected: false,
                ),
                label: const Text('Agua'),
                selected: false,
                onSelected: (_) {},
              ),
              ChoiceChip(
                avatar: const ChipIcon(Icons.bolt_outlined, selected: true),
                label: const Text('Luz'),
                selected: true,
                onSelected: (_) {},
              ),
            ],
          ),
        ),
      ),
    );

    int? textColor(String text) => tester
        .widget<RichText>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        )
        .text
        .style
        ?.color
        ?.toARGB32();
    int? iconColor(IconData icon) => tester
        .widget<RichText>(
          find.descendant(
            of: find.byIcon(icon),
            matching: find.byType(RichText),
          ),
        )
        .text
        .style
        ?.color
        ?.toARGB32();

    expect(textColor('Agua'), AppColors.textPrimary.toARGB32());
    expect(
      iconColor(Icons.water_drop_outlined),
      AppColors.textPrimary.toARGB32(),
    );
    expect(textColor('Luz'), AppColors.white.toARGB32());
    expect(iconColor(Icons.bolt_outlined), AppColors.white.toARGB32());
  });

  group('formularios adaptables', () {
    Future<void> openForm(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showAdaptiveForm<void>(
                  context: context,
                  title: 'Formulario de prueba',
                  builder: (_) => const AdaptiveFormLayout(
                    fields: [Text('Contenido')],
                    footer: Text('Botones'),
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
    }

    testWidgets('PU-594 en el teléfono es una pantalla completa y en la web '
        'una ventana', (tester) async {
      await openForm(tester, const Size(400, 800));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Formulario de prueba'), findsOneWidget);
      // Los botones quedan al final de la pantalla.
      expect(tester.getBottomLeft(find.text('Botones')).dy, greaterThan(700));
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Formulario de prueba'), findsNothing);

      await openForm(tester, const Size(1400, 900));
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Contenido'), findsOneWidget);
    });
  });

  testWidgets('PU-595 al enviar un formulario incompleto se marcan los '
      'campos y se avisa', (tester) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final session = AuthSession.withRepository(FakeAuthRepository())
      ..start(TestUsers.resident());
    final incidents = FakeIncidentRepository();
    final viewModel = RegisterIncidentViewModel(
      session: session,
      housings: FakeHousingRepository(),
      incidents: incidents,
      picker: FakeEvidencePicker(),
    );
    addTearDown(viewModel.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: RegisterIncidentScreen(viewModel: viewModel),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Registrar incidencia'));
    await tester.pumpAndSettle();
    expect(find.text('Revisa los campos marcados en rojo.'), findsOneWidget);
    expect(find.text('Ingresa un título'), findsOneWidget);
    expect(find.text('Elige el tipo de incidencia'), findsOneWidget);
    expect(find.text('Describe el problema'), findsOneWidget);
    expect(incidents.received, isEmpty);
  });
}

/// Deslizar hacia abajo para recargar en las pantallas con datos: se vuelve
/// a consultar sin ocultar lo que ya se muestra.
void _pullToRefresh() {
  Incident incident(int folio) => Incident(
    id: 'inc-$folio',
    folio: folio,
    title: 'Incidencia $folio',
    type: IncidentType.water,
    description: 'Detalles',
    housingId: 'vivienda-4b',
    createdBy: 'uid-residente',
    status: IncidentStatus.pending,
    createdAt: DateTime(2026, 11, folio),
  );

  test(
    'PU-763 la recarga espera el siguiente cambio, o se rinde a tiempo',
    () async {
      final notifier = ValueNotifier(0);
      addTearDown(notifier.dispose);

      var done = false;
      final changed = nextChange(notifier).then((_) => done = true);
      await pumpEventQueue();
      expect(done, isFalse);
      notifier.value = 1;
      await changed;
      expect(done, isTrue);

      // Si nunca llegan datos, no se queda girando para siempre.
      await nextChange(notifier, timeout: const Duration(milliseconds: 10));
    },
  );

  test('PU-764 al recargar el historial del residente se vuelve a consultar '
      'sin borrar lo que ya se ve', () async {
    final incidents = FakeIncidentRepository();
    final viewModel = IncidentHistoryViewModel(
      session: AuthSession.withRepository(FakeAuthRepository())
        ..start(TestUsers.resident()),
      incidents: incidents,
      housings: FakeHousingRepository(),
    );
    addTearDown(viewModel.dispose);

    incidents.housingChanges.add([incident(1)]);
    await pumpEventQueue();
    expect(viewModel.incidents, hasLength(1));
    expect(incidents.watchedHousingIds, ['vivienda-4b']);

    var done = false;
    final refreshed = viewModel.refresh().then((_) => done = true);
    await pumpEventQueue();
    // Se consultó otra vez y lo anterior sigue a la vista.
    expect(incidents.watchedHousingIds, ['vivienda-4b', 'vivienda-4b']);
    expect(viewModel.state, IncidentHistoryState.loaded);
    expect(viewModel.incidents, hasLength(1));
    expect(done, isFalse);

    incidents.housingChanges.add([incident(1), incident(2)]);
    await refreshed;
    expect(viewModel.incidents, hasLength(2));
  });

  test('PU-765 al recargar las incidencias del técnico se vuelve a '
      'consultar', () async {
    final repository = FakeAssignedIncidentRepository();
    final viewModel = AssignedIncidentsViewModel(
      session: AuthSession.withRepository(FakeAuthRepository())
        ..start(TestUsers.technician),
      repository: repository,
    );
    addTearDown(viewModel.dispose);
    expect(repository.requestedTechnicians, [technicianId]);

    final refreshed = viewModel.refresh();
    await pumpEventQueue();
    expect(repository.requestedTechnicians, [technicianId, technicianId]);
    repository.listController.add([assignedItem(assignedIncident(1))]);
    await refreshed;
    expect(viewModel.incidents, hasLength(1));
  });

  testWidgets('PU-766 en Avisos, deslizar hacia abajo vuelve a consultar y '
      'los avisos siguen visibles', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = FakeNotificationRepository();
    addTearDown(repository.close);
    final viewModel = NotificationsViewModel(
      session: AuthSession.withRepository(FakeAuthRepository())
        ..start(TestUsers.resident()),
      repository: repository,
      clock: () => DateTime(2026, 11, 29, 10),
    );
    addTearDown(viewModel.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: NotificationsScreen(viewModel: viewModel),
      ),
    );
    repository.controller.add([notice('n1')]);
    await tester.pump();
    expect(repository.watched, ['uid-residente']);

    await tester.fling(
      find.byKey(const Key('notifications.list')),
      const Offset(0, 400),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(repository.watched, ['uid-residente', 'uid-residente']);
    // Mientras recarga, el aviso sigue a la vista.
    expect(find.text('Incidencia INC-0001 asignada'), findsOneWidget);

    repository.controller.add([notice('n1'), notice('n2', title: 'Otro')]);
    await tester.pumpAndSettle();
    expect(find.text('Otro'), findsOneWidget);
  });
}
