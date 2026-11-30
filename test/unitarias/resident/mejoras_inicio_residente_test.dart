import 'package:fixo/app/routes/route_names.dart';
import 'package:fixo/core/theme/app_theme.dart';
import 'package:fixo/features/auth/presentation/providers/auth_session.dart';
import 'package:fixo/features/incidents/domain/entities/incident.dart';
import 'package:fixo/features/resident/presentation/providers/incident_history_view_model.dart';
import 'package:fixo/features/resident/presentation/screens/resident_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/fakes.dart';
import 'housing_fakes.dart';
import '../incidents/fakes.dart';

/// Inicio del residente: incidencias en curso y acceso para registrar.
void main() {
  Incident incident(
    int folio, {
    String title = 'Fuga',
    IncidentStatus status = IncidentStatus.pending,
  }) => Incident(
    id: 'inc-$folio',
    folio: folio,
    title: title,
    type: IncidentType.water,
    description: 'Descripción',
    housingId: 'vivienda-4b',
    createdBy: 'uid-residente',
    status: status,
    createdAt: DateTime(2026, 10, folio),
  );

  late FakeIncidentRepository incidents;
  late IncidentHistoryViewModel viewModel;
  late List<String?> opened;

  setUp(() {
    incidents = FakeIncidentRepository();
    viewModel = IncidentHistoryViewModel(
      session: AuthSession.withRepository(FakeAuthRepository())
        ..start(TestUsers.resident()),
      incidents: incidents,
      housings: FakeHousingRepository(),
    );
    opened = [];
  });

  tearDown(() => viewModel.dispose());

  Future<void> pump(WidgetTester tester, List<Incident> value) async {
    tester.view
      ..physicalSize = const Size(800, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: ResidentHomeScreen(viewModel: viewModel),
        onGenerateRoute: (settings) {
          opened.add(settings.name);
          return MaterialPageRoute<void>(builder: (_) => const Scaffold());
        },
      ),
    );
    incidents.housingChanges.add(value);
    await tester.pumpAndSettle();
  }

  testWidgets('muestra solo las pendientes, asignadas y en proceso', (
    tester,
  ) async {
    await pump(tester, [
      incident(1, title: 'Pendiente'),
      incident(2, title: 'Asignada', status: IncidentStatus.assigned),
      incident(3, title: 'En proceso', status: IncidentStatus.inProgress),
      incident(4, title: 'Terminada', status: IncidentStatus.resolved),
      incident(5, title: 'Descartada', status: IncidentStatus.rejected),
    ]);

    expect(find.text('INC-0001'), findsOneWidget);
    expect(find.text('INC-0002'), findsOneWidget);
    expect(find.text('INC-0003'), findsOneWidget);
    expect(find.text('INC-0004'), findsNothing);
    expect(find.text('INC-0005'), findsNothing);
    expect(find.byKey(const Key('residentHome.register')), findsOneWidget);
  });

  testWidgets('sin incidencias en curso lo indica y permite registrar', (
    tester,
  ) async {
    await pump(tester, [incident(4, status: IncidentStatus.resolved)]);

    expect(find.text(ResidentHomeScreen.emptyMessage), findsOneWidget);
    await tester.tap(find.byKey(const Key('residentHome.register')));
    await tester.pumpAndSettle();
    expect(opened, [RouteNames.registerIncident]);
  });
}
