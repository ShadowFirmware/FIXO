import 'package:flutter/material.dart';

import '../../../../app/routes/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/fixo_app_bar.dart';
import '../../../auth/presentation/providers/auth_session.dart';
import '../../../incidents/domain/entities/incident.dart';
import '../providers/incident_history_view_model.dart';
import '../widgets/incident_history_card.dart';
import 'incident_history_screen.dart' show HistoryMessage;

/// Inicio del residente: las incidencias de su departamento que siguen en
/// curso (pendientes, asignadas o en proceso) y el acceso para registrar una
/// nueva. Las demás se consultan en el historial.
class ResidentHomeScreen extends StatefulWidget {
  const ResidentHomeScreen({super.key, this.viewModel});

  /// Solo para pruebas; normalmente la pantalla crea el suyo.
  final IncidentHistoryViewModel? viewModel;

  static const activeStatuses = {
    IncidentStatus.pending,
    IncidentStatus.assigned,
    IncidentStatus.inProgress,
  };

  static const emptyMessage = 'No tienes incidencias en curso.';

  @override
  State<ResidentHomeScreen> createState() => _ResidentHomeScreenState();
}

class _ResidentHomeScreenState extends State<ResidentHomeScreen> {
  late final _viewModel = widget.viewModel ?? IncidentHistoryViewModel();

  @override
  void dispose() {
    if (widget.viewModel == null) _viewModel.dispose();
    super.dispose();
  }

  void _register() => Navigator.pushNamed(context, RouteNames.registerIncident);

  Widget _registerButton() => FilledButton.icon(
    key: const Key('residentHome.register'),
    onPressed: _register,
    style: FilledButton.styleFrom(minimumSize: const Size(220, 48)),
    icon: const Icon(Icons.add_rounded),
    label: const Text('Registrar incidencia'),
  );

  @override
  Widget build(BuildContext context) {
    final name = AuthSession.instance.currentUser?.name;
    // Fuera del Scaffold el MediaQuery no incluye la barra superior.
    final padding = FixoAppBar.bodyPaddingOf(context, withSubtitle: true);

    return Scaffold(
      backgroundColor: AppColors.surfaceAlt,
      extendBodyBehindAppBar: true,
      appBar: FixoAppBar(
        title: 'Inicio',
        subtitle: name == null ? null : 'Hola, $name',
      ),
      body: RefreshIndicator(
        onRefresh: _viewModel.refresh,
        edgeOffset: padding.top,
        child: ListenableBuilder(
          listenable: _viewModel,
          builder: (context, _) => CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  padding.top + 16,
                  20,
                  padding.bottom + 24,
                ),
                sliver: _content(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content() {
    switch (_viewModel.state) {
      case IncidentHistoryState.loading:
        return const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        );
      case IncidentHistoryState.error:
        return SliverFillRemaining(
          hasScrollBody: false,
          child: HistoryMessage(
            icon: Icons.error_outline_rounded,
            message: _viewModel.errorMessage!,
            action: _registerButton(),
          ),
        );
      case IncidentHistoryState.loaded:
        final active = [
          for (final incident in _viewModel.incidents)
            if (ResidentHomeScreen.activeStatuses.contains(incident.status))
              incident,
        ];
        if (active.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: HistoryMessage(
              icon: Icons.task_alt_rounded,
              message: ResidentHomeScreen.emptyMessage,
              action: _registerButton(),
            ),
          );
        }
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _registerButton(),
                  const SizedBox(height: 20),
                  Text(
                    'Incidencias en curso',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            SliverList.separated(
              itemCount: active.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final incident = active[index];
                return IncidentHistoryCard(
                  key: ValueKey(incident.id),
                  incident: incident,
                  onTap: () => Navigator.pushNamed(
                    context,
                    RouteNames.incidentDetail,
                    arguments: incident.id,
                  ),
                );
              },
            ),
          ],
        );
    }
  }
}
