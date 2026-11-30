import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fixo/app/routes/route_names.dart';
import 'package:fixo/core/errors/incident_failure.dart';
import 'package:fixo/core/theme/app_theme.dart';
import 'package:fixo/features/admin/data/datasources/incident_admin_remote_data_source.dart';
import 'package:fixo/features/admin/data/models/account_activation_plan.dart';
import 'package:fixo/features/admin/data/models/conduct_sanction_plan.dart';
import 'package:fixo/features/admin/data/repositories/incident_admin_repository_impl.dart';
import 'package:fixo/features/admin/presentation/providers/admin_incident_history_view_model.dart';
import 'package:fixo/features/admin/presentation/widgets/history_incident_detail.dart';
import 'package:fixo/features/auth/domain/entities/app_user.dart';
import 'package:fixo/features/conduct_reports/domain/entities/conduct_report.dart';
import 'package:fixo/features/incidents/domain/entities/incident.dart';
import 'package:fixo/features/notifications/domain/entities/app_notification.dart';
import 'package:fixo/features/notifications/presentation/providers/notifications_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'admin_history_fakes.dart';
import 'pending_incidents_fakes.dart';

/// HU-7.4 Gestionar estado de conducta y sanciones.
void main() {
  _removedAccount();
  _reactivationAndReassignment();

  final now = DateTime(2026, 11, 25, 10);

  test('Al habilitar a un residente se le vuelve a registrar en su vivienda '
      'si sigue libre', () {
    HousingRelink relink(Map<String, dynamic>? housing) =>
        AccountActivationPlan.relink(uid: 'u1', housing: housing);

    expect(
      relink({'activa': true, 'residenteActivoId': null}),
      HousingRelink.assign,
    );
    expect(
      relink({'activa': true, 'residenteActivoId': 'u1'}),
      HousingRelink.keep,
    );
    expect(
      relink({'activa': true, 'residenteActivoId': 'u2'}),
      HousingRelink.release,
    );
    expect(
      relink({'activa': false, 'residenteActivoId': null}),
      HousingRelink.release,
    );
    expect(relink(null), HousingRelink.release);
  });

  group('ConductSanctionPlan', () {
    test('PU-740 estado de conducta según los reportes validados', () {
      expect(ConductSanctionPlan.conductStatusFor(1).value, 'bueno');
      expect(ConductSanctionPlan.conductStatusFor(2).value, 'medio');
      expect(ConductSanctionPlan.conductStatusFor(3).value, 'medio');
      expect(ConductSanctionPlan.conductStatusFor(4).value, 'malo');
      expect(ConductSanctionPlan.conductStatusFor(5).value, 'malo');
    });

    test('PU-741 días de suspensión progresiva', () {
      expect(ConductSanctionPlan.suspensionDaysFor(1), 0);
      expect(ConductSanctionPlan.suspensionDaysFor(2), 5);
      expect(ConductSanctionPlan.suspensionDaysFor(3), 10);
      expect(ConductSanctionPlan.suspensionDaysFor(4), 20);
      expect(ConductSanctionPlan.suspensionDaysFor(5), 0);
    });

    test('PU-742 deshabilita la cuenta a partir del quinto reporte', () {
      expect(ConductSanctionPlan.disablesAccount(4), isFalse);
      expect(ConductSanctionPlan.disablesAccount(5), isTrue);
      expect(ConductSanctionPlan.disablesAccount(6), isTrue);
    });

    test('PU-743 el primer reporte validado solo advierte', () {
      final update = ConductSanctionPlan.userUpdate(
        user: {
          'rol': 'residente',
          'reportesValidados': 0,
          'estadoCuenta': 'activa',
        },
        decision: ConductReportStatus.validated,
        now: now,
      );
      expect(update['reportesValidados'], 1);
      expect(update['estadoConducta'], 'bueno');
      expect(update.containsKey('estadoCuenta'), isFalse);
    });

    test('PU-744 el segundo reporte validado suspende 5 días', () {
      final update = ConductSanctionPlan.userUpdate(
        user: {
          'rol': 'residente',
          'reportesValidados': 1,
          'estadoCuenta': 'activa',
        },
        decision: ConductReportStatus.validated,
        now: now,
      );
      expect(update['reportesValidados'], 2);
      expect(update['estadoConducta'], 'medio');
      expect(update['estadoCuenta'], 'suspendida');
      expect(update['suspendidaHasta'], isA<Timestamp>());
    });

    test('PU-745 el quinto reporte validado deshabilita la cuenta', () {
      final update = ConductSanctionPlan.userUpdate(
        user: {
          'rol': 'residente',
          'reportesValidados': 4,
          'estadoCuenta': 'activa',
        },
        decision: ConductReportStatus.validated,
        now: now,
      );
      expect(update['reportesValidados'], 5);
      expect(update['estadoConducta'], 'malo');
      expect(update['estadoCuenta'], 'deshabilitada');
    });

    test('PU-746 un técnico con incidencias activas difiere la suspensión', () {
      final update = ConductSanctionPlan.userUpdate(
        user: {
          'rol': 'tecnico',
          'reportesValidados': 1,
          'estadoCuenta': 'activa',
          'disponible': true,
        },
        decision: ConductReportStatus.validated,
        now: now,
        hasActiveIncidents: true,
      );
      expect(update['estadoCuenta'], 'activa');
      expect(update['disponible'], isFalse);
      expect(update['suspensionPendiente'], isTrue);
      expect(update['diasSuspensionPendiente'], 5);
    });

    test('PU-747 la suspensión diferida se aplica cuando ya no hay '
        'incidencias activas', () {
      final changes = ConductSanctionPlan.applyPendingSuspension({
        'suspensionPendiente': true,
        'diasSuspensionPendiente': 5,
      }, now: now);
      expect(changes['estadoCuenta'], 'suspendida');
      expect(changes['suspendidaHasta'], isA<Timestamp>());
      expect(changes['suspensionPendiente'], isFalse);

      // Sin suspensión pendiente no cambia nada.
      expect(
        ConductSanctionPlan.applyPendingSuspension({
          'suspensionPendiente': false,
        }, now: now),
        isEmpty,
      );
    });

    test('PU-748 un reporte rechazado no cambia al usuario', () {
      final update = ConductSanctionPlan.userUpdate(
        user: {
          'rol': 'residente',
          'reportesValidados': 1,
          'estadoCuenta': 'activa',
        },
        decision: ConductReportStatus.rejected,
        now: now,
      );
      expect(update, isEmpty);
    });

    test('PU-762 el aviso dice el nombre del motivo, no el valor guardado', () {
      expect(
        ConductSanctionPlan.reasonLabel('falta_cooperacion'),
        'Falta de cooperación',
      );
      expect(ConductSanctionPlan.reasonLabel('retraso'), 'Retraso');
      expect(ConductSanctionPlan.reasonLabel(' Otro texto '), 'Otro texto');
      expect(ConductSanctionPlan.reasonLabel(null), '');

      final warning = ConductSanctionPlan.notices(
        userId: 'u1',
        reportId: 'r1',
        validatedReports: 1,
        reason: ConductSanctionPlan.reasonLabel('falta_cooperacion'),
        now: now,
      ).single;
      expect(warning['mensaje'], contains('Motivo: Falta de cooperación'));
      expect(warning['mensaje'], isNot(contains('falta_cooperacion')));
    });

    test('PU-749 avisos de la sanción: advertencia y suspensión o '
        'deshabilitación', () {
      final suspended = ConductSanctionPlan.notices(
        userId: 'u1',
        reportId: 'r1',
        validatedReports: 2,
        reason: 'insultos',
        now: now,
        suspendedUntil: now.add(const Duration(days: 5)),
      );
      expect(suspended.map((n) => n['tipo']), [
        'advertencia_conducta',
        'cuenta_suspendida',
      ]);

      final disabled = ConductSanctionPlan.notices(
        userId: 'u1',
        reportId: 'r1',
        validatedReports: 5,
        reason: '',
        now: now,
        suspendedUntil: null,
      );
      expect(disabled.map((n) => n['tipo']), [
        'advertencia_conducta',
        'cuenta_deshabilitada',
      ]);
    });
  });
}

/// Reactivación por el administrador y reasignación de las incidencias de
/// un técnico con una suspensión pendiente (HU-7.4).
void _reactivationAndReassignment() {
  AppUser technician(String uid, String specialty) => AppUser(
    uid: uid,
    name: uid,
    email: '$uid@correo.com',
    phone: '7774445566',
    role: UserRole.technician,
    accountStatus: AccountStatus.active,
    specialty: specialty,
    available: true,
  );

  test('PU-758 al habilitar una cuenta deshabilitada se avisa de la '
      'reactivación; una dada de baja no', () {
    final notice = AccountActivationPlan.notice(
      uid: 'u1',
      user: {'estadoCuenta': 'deshabilitada'},
    );
    expect(notice?['usuarioId'], 'u1');
    expect(notice?['tipo'], NotificationType.accountReactivated.value);
    expect(notice?['titulo'], 'Cuenta reactivada');
    expect(notice?['mensaje'], contains('El administrador reactivó tu cuenta'));

    for (final status in ['baja', 'activa', 'suspendida']) {
      expect(
        AccountActivationPlan.notice(uid: 'u1', user: {'estadoCuenta': status}),
        isNull,
        reason: status,
      );
    }
    expect(AccountActivationPlan.notice(uid: 'u1', user: null), isNull);

    expect(AccountActivationPlan.update(technician: true), {
      'estadoCuenta': 'activa',
      'disponible': true,
    });
    expect(AccountActivationPlan.update(technician: false), {
      'estadoCuenta': 'activa',
    });
  });

  test('PU-759 el aviso de un técnico con incidencias activas pide '
      'reasignarlas y lleva al historial', () {
    final notice = ConductSanctionPlan.activeIncidentsNotice(
      adminId: 'uid-admin',
      technicianId: 'tec-juan',
      technicianName: 'Juan Pérez',
      suspensionDays: 5,
    );
    expect(notice['usuarioId'], 'uid-admin');
    expect(notice['tipo'], NotificationType.technicianActiveIncidents.value);
    expect(notice['titulo'], 'Técnico con incidencias activas');
    expect(notice['refId'], 'tec-juan');
    expect(notice['mensaje'], contains('Juan Pérez'));
    expect(notice['mensaje'], contains('5 días'));
    expect(notice['mensaje'], contains('desde el historial'));

    const read = AppNotification(
      id: 'n1',
      userId: 'uid-admin',
      type: NotificationType.technicianActiveIncidents,
      title: 'Técnico con incidencias activas',
      message: '',
      refId: 'tec-juan',
    );
    expect(NotificationsViewModel.destinationOf(UserRole.admin, read), (
      RouteNames.adminIncidentHistory,
      null,
    ));
    expect(
      NotificationsViewModel.destinationOf(UserRole.technician, read),
      isNull,
    );
  });

  test('PU-760 se reasignan solo las incidencias activas, a otro técnico, y '
      'se traducen los errores', () async {
    final repository = FakeIncidentAdminRepository()
      ..technicians = [
        technician('tec-juan', 'Agua'),
        technician('tec-luis', 'Luz'),
      ];
    final viewModel = AdminIncidentHistoryViewModel(repository: repository);
    addTearDown(viewModel.dispose);

    final assigned = historyRecord(
      historyIncident(
        1,
        status: IncidentStatus.assigned,
        technicianId: 'tec-juan',
      ),
      technicianName: 'Juan',
    );
    expect(AdminIncidentHistoryViewModel.canReassign(assigned), isTrue);
    expect(
      AdminIncidentHistoryViewModel.canReassign(
        historyRecord(
          historyIncident(
            2,
            status: IncidentStatus.inProgress,
            technicianId: 'tec-juan',
          ),
        ),
      ),
      isTrue,
    );
    for (final status in [
      IncidentStatus.pending,
      IncidentStatus.resolved,
      IncidentStatus.rejected,
    ]) {
      expect(
        AdminIncidentHistoryViewModel.canReassign(
          historyRecord(historyIncident(3, status: status, technicianId: 'x')),
        ),
        isFalse,
        reason: status.label,
      );
    }

    // No se ofrece el técnico que ya la tiene.
    expect((await viewModel.techniciansFor(assigned)).map((t) => t.uid), [
      'tec-luis',
    ]);

    expect(await viewModel.reassign(assigned, 'tec-luis'), isNull);
    expect(repository.reassigned, {'inc-1': 'tec-luis'});

    repository.actionError = IncidentFailure.technicianUnavailable;
    expect(
      await viewModel.reassign(assigned, 'tec-luis'),
      IncidentFailure.technicianUnavailable.message,
    );
    expect(
      await viewModel.reassign(
        historyRecord(historyIncident(4, status: IncidentStatus.resolved)),
        'tec-luis',
      ),
      IncidentFailure.notReassignable.message,
    );

    // El repositorio traduce las reglas de la transacción.
    Future<void> repositoryFails(Object error) => IncidentAdminRepositoryImpl(
      remote: FakeIncidentAdminRemoteDataSource()..actionError = error,
    ).reassign(incidentId: 'inc-1', technicianId: 'tec-luis');
    await expectLater(
      repositoryFails(const IncidentNotPendingException()),
      throwsA(same(IncidentFailure.notReassignable)),
    );
    await expectLater(
      repositoryFails(const TechnicianUnavailableException()),
      throwsA(same(IncidentFailure.technicianUnavailable)),
    );
    final remote = FakeIncidentAdminRemoteDataSource();
    await IncidentAdminRepositoryImpl(remote: remote)
        .reassign(incidentId: 'inc-1', technicianId: 'tec-luis');
    expect(remote.reassigned, {'inc-1': 'tec-luis'});
  });

  testWidgets('PU-761 desde el detalle del historial se reasigna la '
      'incidencia a otro técnico, con el recomendado primero', (tester) async {
    tester.view
      ..physicalSize = const Size(430, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = FakeIncidentAdminRepository()
      ..technicians = [
        technician('tec-juan', 'Agua'),
        technician('tec-luis', 'Luz'),
        technician('tec-ana', 'Agua'),
      ];
    final viewModel = AdminIncidentHistoryViewModel(repository: repository);
    addTearDown(viewModel.dispose);
    final assigned = historyRecord(
      historyIncident(
        1,
        status: IncidentStatus.assigned,
        technicianId: 'tec-juan',
      ),
      technicianName: 'Juan',
    );
    final resolved = historyRecord(
      historyIncident(2, status: IncidentStatus.resolved),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => showHistoryIncidentDetail(
                    context,
                    assigned,
                    viewModel: viewModel,
                  ),
                  child: const Text('Abrir asignada'),
                ),
                TextButton(
                  onPressed: () => showHistoryIncidentDetail(
                    context,
                    resolved,
                    viewModel: viewModel,
                  ),
                  child: const Text('Abrir resuelta'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Una resuelta no se puede reasignar.
    await tester.tap(find.text('Abrir resuelta'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('historyDetail.reassign')), findsNothing);
    await tester.tap(find.byKey(const Key('historyDetail.close')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Abrir asignada'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('historyDetail.reassign')));
    await tester.pumpAndSettle();

    // No aparece el técnico actual; la de Agua va primero y recomendada.
    expect(find.byKey(const Key('assign.technician.tec-juan')), findsNothing);
    expect(find.byKey(const Key('assign.recommended.tec-ana')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('assign.technician.tec-ana'))).dy,
      lessThan(
        tester
            .getTopLeft(find.byKey(const Key('assign.technician.tec-luis')))
            .dy,
      ),
    );

    // Sin elegir no se reasigna.
    await tester.tap(find.text('Reasignar'));
    await tester.pumpAndSettle();
    expect(find.text('Selecciona un técnico'), findsOneWidget);
    expect(repository.reassigned, isEmpty);

    await tester.tap(find.byKey(const Key('assign.technician.tec-ana')));
    await tester.pump();
    await tester.tap(find.text('Reasignar'));
    await tester.pumpAndSettle();
    expect(repository.reassigned, {'inc-1': 'tec-ana'});
    expect(find.text('Incidencia INC-0001 reasignada.'), findsOneWidget);
  });
}

/// Reportes validados contra una cuenta dada de baja.
void _removedAccount() {
  final now = DateTime(2026, 11, 29, 10);

  test('PU-772 una cuenta dada de baja sigue dada de baja: el reporte cuenta '
      'como antecedente, pero no se suspende ni se deshabilita', () {
    Map<String, dynamic> removed(int reports) => {
      'rol': 'residente',
      'estadoCuenta': 'baja',
      'reportesValidados': reports,
    };
    expect(ConductSanctionPlan.isRemoved(removed(0)), isTrue);
    expect(ConductSanctionPlan.isRemoved({'estadoCuenta': 'activa'}), isFalse);

    // Segundo reporte: sin la cuenta dada de baja se suspendería 5 días.
    final second = ConductSanctionPlan.userUpdate(
      user: removed(1),
      decision: ConductReportStatus.validated,
      now: now,
    );
    expect(second, {'reportesValidados': 2, 'estadoConducta': 'medio'});

    // Quinto: se deshabilitaría.
    final fifth = ConductSanctionPlan.userUpdate(
      user: removed(4),
      decision: ConductReportStatus.validated,
      now: now,
    );
    expect(fifth, {'reportesValidados': 5, 'estadoConducta': 'malo'});

    // Solo la advertencia, sin avisos de suspensión ni de deshabilitación.
    final notices = ConductSanctionPlan.notices(
      userId: 'u1',
      reportId: 'r1',
      validatedReports: 5,
      reason: 'Insultos',
      now: now,
      accountRemoved: true,
    );
    expect(notices.map((n) => n['tipo']), ['advertencia_conducta']);
  });
}
