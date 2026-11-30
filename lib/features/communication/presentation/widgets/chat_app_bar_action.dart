import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/routes/route_names.dart';
import '../../../../shared/widgets/fixo_app_bar.dart';
import '../../../auth/presentation/providers/auth_session.dart';
import '../../data/repositories/chat_repository_impl.dart';
import '../../domain/entities/chat_unread.dart';
import '../../domain/repositories/chat_repository.dart';

/// Botón del chat en el detalle de la incidencia, con el número de mensajes
/// nuevos de la otra persona (HU-5.1). Al tocarlo se abre el chat.
class ChatAppBarAction extends StatefulWidget {
  const ChatAppBarAction({
    super.key,
    required this.incidentId,
    this.session,
    this.repository,
  });

  final String incidentId;

  /// Solo para pruebas; normalmente se usan la sesión y el repositorio de
  /// la app.
  final AuthSession? session;
  final ChatRepository? repository;

  @override
  State<ChatAppBarAction> createState() => _ChatAppBarActionState();
}

class _ChatAppBarActionState extends State<ChatAppBarAction> {
  StreamSubscription<int>? _subscription;
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    final userId = (widget.session ?? AuthSession.instance).currentUser?.uid;
    if (userId == null) return;
    try {
      _subscription = (widget.repository ?? ChatRepositoryImpl())
          .watchUnreadCount(incidentId: widget.incidentId, userId: userId)
          .listen(
            (unread) {
              if (mounted) setState(() => _unread = unread);
            },
            // Si no se puede consultar, el botón se muestra sin número.
            onError: (_) {},
          );
    } catch (_) {
      // Igual: sin número.
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = ChatUnread.label(_unread);
    return FixoAppBarAction(
      key: const Key('detail.chat'),
      icon: Icons.forum_outlined,
      tooltip: label.isEmpty ? 'Chat' : 'Chat, $label mensajes nuevos',
      badge: label,
      onPressed: () => Navigator.pushNamed(
        context,
        RouteNames.incidentChat,
        arguments: widget.incidentId,
      ),
    );
  }
}
