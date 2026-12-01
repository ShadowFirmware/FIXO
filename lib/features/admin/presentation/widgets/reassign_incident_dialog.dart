import 'package:flutter/material.dart';

import '../../../../core/errors/incident_failure.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/adaptive_form.dart';
import '../../../../shared/widgets/form_error_banner.dart';
import '../../../auth/domain/entities/app_user.dart';
import '../../domain/entities/history_incident.dart';
import '../providers/admin_incident_history_view_model.dart';
import 'assign_incident_dialog.dart';
import 'history_incident_widgets.dart';
import 'pending_incident_widgets.dart';

/// Elige otro técnico para una incidencia Asignada o En proceso y la
/// reasigna (HU-7.4). Avisa con un mensaje si se reasignó o por qué no.
Future<void> reassignIncident(
  BuildContext context,
  AdminIncidentHistoryViewModel viewModel,
  HistoryIncident record,
) async {
  final technicianId = await showAdaptiveForm<String>(
    context: context,
    title: 'Reasignar ${record.incident.reportNumber}',
    builder: (_) => ReassignIncidentDialog(
      record: record,
      loadTechnicians: () => viewModel.techniciansFor(record),
    ),
  );
  if (technicianId == null || !context.mounted) return;

  final error = await viewModel.reassign(record, technicianId);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          error ?? 'Incidencia ${record.incident.reportNumber} reasignada.',
        ),
      ),
    );
}

/// Formulario para elegir al técnico nuevo. Se cierra con su UID, o `null`
/// si se cancela.
class ReassignIncidentDialog extends StatefulWidget {
  const ReassignIncidentDialog({
    super.key,
    required this.record,
    required this.loadTechnicians,
  });

  final HistoryIncident record;
  final Future<List<AppUser>> Function() loadTechnicians;

  static const missingTechnicianMessage = 'Selecciona un técnico';

  @override
  State<ReassignIncidentDialog> createState() => _ReassignIncidentDialogState();
}

class _ReassignIncidentDialogState extends State<ReassignIncidentDialog> {
  late Future<List<AppUser>> _technicians = widget.loadTechnicians();
  String? _technicianId;
  String? _error;

  void _retry() => setState(() {
    _technicianId = null;
    _technicians = widget.loadTechnicians();
  });

  void _confirm() {
    if (_technicianId == null) {
      setState(() => _error = ReassignIncidentDialog.missingTechnicianMessage);
      return;
    }
    Navigator.pop(context, _technicianId);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final incident = widget.record.incident;

    return AdaptiveFormLayout(
      fields: [
        Text(
          incident.title,
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          '${incident.type.label} · ${widget.record.housingLabel} · '
          '${incident.status.label}',
          style: textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        Text(
          'Técnico actual: ${technicianLabel(widget.record)}. La hora '
          'estimada de llegada no cambia. Si el técnico actual se queda sin '
          'incidencias activas, se le aplica la sanción que tenga pendiente.',
          style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 20),
        Text(
          'Nuevo técnico',
          style: textTheme.titleSmall?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<AppUser>>(
          future: _technicians,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      snapshot.error is IncidentFailure
                          ? snapshot.error.toString()
                          : IncidentFailure.actionFailed.message,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('reassign.retry'),
                    onPressed: _retry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Reintentar'),
                  ),
                ],
              );
            }
            final list = snapshot.data ?? const [];
            if (list.isEmpty) {
              return const Text(
                'No hay otros técnicos disponibles en este momento.',
              );
            }
            return TechnicianPicker(
              technicians: AssignIncidentDialog.recommendedFirst(
                list,
                incident.type,
              ),
              incidentType: incident.type,
              selectedId: _technicianId,
              onSelected: (id) => setState(() {
                _technicianId = id;
                _error = null;
              }),
            );
          },
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          FormErrorBanner(message: _error!),
        ],
      ],
      footer: DialogButtons(
        key: const Key('reassign.buttons'),
        onCancel: () => Navigator.pop(context),
        confirmLabel: 'Reasignar',
        onConfirm: _confirm,
      ),
    );
  }
}
