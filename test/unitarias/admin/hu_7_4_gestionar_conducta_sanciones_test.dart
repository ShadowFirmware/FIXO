import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fixo/features/admin/data/models/conduct_sanction_plan.dart';
import 'package:fixo/features/conduct_reports/domain/entities/conduct_report.dart';
import 'package:flutter_test/flutter_test.dart';

/// HU-7.4 Gestionar estado de conducta y sanciones.
void main() {
  final now = DateTime(2026, 11, 25, 10);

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
