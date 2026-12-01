import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/adaptive_form.dart';
import '../../../../shared/widgets/detail_section.dart';
import '../../../incidents/domain/entities/incident.dart';
import '../../../incidents/presentation/widgets/evidence_gallery.dart';
import '../../../incidents/presentation/widgets/incident_status_view.dart';
import '../../domain/entities/history_incident.dart';
import '../providers/admin_incident_history_view_model.dart';
import 'history_incident_widgets.dart';
import 'reassign_incident_dialog.dart';

/// Detalle completo de una incidencia del historial (HU-4.11). Si se indica
/// [viewModel] y la incidencia está Asignada o En proceso, ofrece
/// reasignarla a otro técnico (HU-7.4).
Future<void> showHistoryIncidentDetail(
  BuildContext context,
  HistoryIncident record, {
  AdminIncidentHistoryViewModel? viewModel,
}) async {
  final incident = record.incident;
  final reassignable =
      viewModel != null && AdminIncidentHistoryViewModel.canReassign(record);
  final reassign = await showAdaptiveForm<bool>(
    context: context,
    title: 'Detalle de la incidencia',
    maxWidth: 560,
    backgroundColor: AppColors.surfaceAlt,
    builder: (context) => AdaptiveFormLayout(
      fields: [
        DetailHeader(
          number: incident.reportNumber,
          title: incident.title,
          badge: IncidentStatusBadge(status: incident.status),
        ),
        ..._detailSections(record),
        const SizedBox(height: 20),
        DetailSection(
          title: 'Evidencias',
          children: [
            _EvidenceSection(
              key: const Key('historyDetail.before'),
              title: 'Evidencias del residente (antes)',
              urls: incident.evidenceBefore,
              emptyText: 'El residente no adjuntó evidencias.',
            ),
            _EvidenceSection(
              key: const Key('historyDetail.after'),
              title: 'Evidencias del técnico (después)',
              urls: incident.evidenceAfter,
              emptyText: afterEvidenceEmptyText(incident.status),
            ),
          ],
        ),
      ],
      footer: reassignable
          ? Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('historyDetail.close'),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cerrar'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('historyDetail.reassign'),
                    onPressed: () => Navigator.pop(context, true),
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('Reasignar técnico'),
                  ),
                ),
              ],
            )
          : OutlinedButton(
              key: const Key('historyDetail.close'),
              onPressed: () => Navigator.pop(context),
              child: const Text('Cerrar'),
            ),
    ),
  );
  if (reassign == true && viewModel != null && context.mounted) {
    await reassignIncident(context, viewModel, record);
  }
}

/// Datos del detalle como pares (etiqueta, valor). Solo aparecen la hora
/// estimada, el inicio de la atención, la solución y el rechazo cuando la
/// incidencia los tiene.
List<(String, String)> historyDetailRows(HistoryIncident record) {
  final incident = record.incident;
  String orMissing(String? text) =>
      text == null || text.trim().isEmpty ? 'Sin registrar' : text.trim();

  return [
    ('Tipo', incident.type.label),
    ('Departamento', record.housingLabel),
    ('Reportada por', record.reporterName),
    ('Técnico asignado', technicianLabel(record)),
    ('Fecha de creación', formatHistoryDate(incident.createdAt)),
    if (incident.estimatedTime != null)
      ('Hora estimada de llegada', formatHistoryDate(incident.estimatedTime)),
    if (incident.startedAt != null)
      ('Inicio de la atención', formatHistoryDate(incident.startedAt)),
    ('Fecha de resolución', formatHistoryDate(incident.resolvedAt)),
    ('Detalles', orMissing(incident.description)),
    if (incident.status == IncidentStatus.resolved || incident.solution != null)
      ('Solución', orMissing(incident.solution)),
    if (incident.status == IncidentStatus.rejected) ...[
      ('Motivo del rechazo', orMissing(incident.rejectionComment)),
      ('Fecha del rechazo', formatHistoryDate(incident.rejectedAt)),
    ],
  ];
}

/// Ícono y sección de cada dato de [historyDetailRows].
const _rowStyles = <String, (IconData, String)>{
  'Tipo': (Icons.category_outlined, 'Información general'),
  'Departamento': (Icons.apartment_rounded, 'Información general'),
  'Reportada por': (Icons.person_outline_rounded, 'Información general'),
  'Fecha de creación': (Icons.calendar_today_outlined, 'Información general'),
  'Detalles': (Icons.notes_rounded, 'Información general'),
  'Técnico asignado': (Icons.engineering_outlined, 'Atención'),
  'Hora estimada de llegada': (Icons.schedule_rounded, 'Atención'),
  'Inicio de la atención': (Icons.play_circle_outline_rounded, 'Atención'),
  'Fecha de resolución': (Icons.event_available_outlined, 'Atención'),
  'Solución': (Icons.task_alt_rounded, 'Atención'),
  'Motivo del rechazo': (Icons.comment_outlined, 'Rechazo'),
  'Fecha del rechazo': (Icons.event_busy_outlined, 'Rechazo'),
};

/// Los datos de [record] agrupados en tarjetas.
List<Widget> _detailSections(HistoryIncident record) {
  final sections = <String, List<Widget>>{};
  for (final (label, value) in historyDetailRows(record)) {
    final (icon, section) = _rowStyles[label]!;
    (sections[section] ??= []).add(
      DetailRow(icon: icon, label: label, value: value),
    );
  }
  return [
    for (final MapEntry(key: title, value: rows) in sections.entries) ...[
      const SizedBox(height: 20),
      DetailSection(title: title, children: rows),
    ],
  ];
}

/// Por qué no hay evidencias del técnico: el técnico las registra al
/// resolver la incidencia.
String afterEvidenceEmptyText(IncidentStatus status) => switch (status) {
  IncidentStatus.resolved => 'El técnico no adjuntó evidencias.',
  IncidentStatus.rejected => 'La incidencia fue rechazada; no hay solución.',
  _ => 'El técnico las agregará al resolver la incidencia.',
};

/// Título y miniaturas de un grupo de evidencias.
class _EvidenceSection extends StatelessWidget {
  const _EvidenceSection({
    super.key,
    required this.title,
    required this.urls,
    required this.emptyText,
  });

  final String title;
  final List<String> urls;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            urls.isEmpty ? title : '$title · ${urls.length}',
            style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (urls.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                emptyText,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            )
          else
            EvidenceGallery(urls: urls),
        ],
      ),
    );
  }
}
