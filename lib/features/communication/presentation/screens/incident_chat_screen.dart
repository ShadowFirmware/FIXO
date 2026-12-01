import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/fixo_app_bar.dart';
import '../providers/chat_view_model.dart';
import '../widgets/chat_widgets.dart';

/// HU-5.1 Comunicarse mediante chat dentro de una incidencia.
class IncidentChatScreen extends StatefulWidget {
  const IncidentChatScreen({
    super.key,
    required this.incidentId,
    this.viewModel,
  });

  final String incidentId;

  /// Solo para pruebas; normalmente la pantalla crea el suyo.
  final ChatViewModel? viewModel;

  @override
  State<IncidentChatScreen> createState() => _IncidentChatScreenState();
}

class _IncidentChatScreenState extends State<IncidentChatScreen> {
  late final _viewModel =
      widget.viewModel ?? ChatViewModel(incidentId: widget.incidentId);
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    if (widget.viewModel == null) _viewModel.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text;
    final error = await _viewModel.send(text);
    if (!mounted) return;
    if (error == null) {
      _input.clear();
      return;
    }
    // Si falla, el texto se conserva para volver a intentarlo.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) => Scaffold(
        backgroundColor: AppColors.surfaceAlt,
        appBar: FixoAppBar(
          title: 'Chat de la incidencia',
          subtitle: switch (_viewModel.incident) {
            final incident? => '${incident.reportNumber} · ${incident.title}',
            null => null,
          },
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Ambos ven que la conversación queda guardada, aunque todavía
            // no haya mensajes.
            if (_viewModel.state == ChatState.ready) const ChatHistoryNote(),
            Expanded(child: _body()),
            // Solo se escribe si se pudo abrir el chat y no es de solo
            // lectura; si lo es, se explica por qué.
            if (_viewModel.state == ChatState.ready)
              if (_viewModel.readOnlyReason case final reason?)
                ChatNotice(message: reason)
              else
                ChatComposer(
                  controller: _input,
                  onSend: _send,
                  sending: _viewModel.isSending,
                ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final vm = _viewModel;
    switch (vm.state) {
      case ChatState.loading:
        return const Center(child: CircularProgressIndicator());
      case ChatState.error || ChatState.denied:
        return ChatMessageView(
          icon: vm.state == ChatState.denied
              ? Icons.lock_outline_rounded
              : Icons.error_outline_rounded,
          text: vm.errorMessage ?? '',
          action: vm.state == ChatState.error
              ? FilledButton.icon(
                  key: const Key('chat.retry'),
                  onPressed: vm.load,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reintentar'),
                )
              : null,
        );
      case ChatState.ready when vm.messages.isEmpty:
        return ChatMessageView(
          icon: Icons.forum_outlined,
          text: vm.canWrite
              ? ChatViewModel.noMessagesMessage
              : ChatViewModel.noMessagesReadOnlyMessage,
        );
      case ChatState.ready:
        final messages = vm.messages;
        return ListView.builder(
          key: const Key('chat.messages'),
          // Invertida para que el último mensaje quede abajo y a la vista,
          // también cuando llega uno nuevo.
          reverse: true,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          itemCount: messages.length,
          itemBuilder: (context, index) {
            final position = messages.length - 1 - index;
            final message = messages[position];
            final mine = vm.isMine(message);
            final bubble = ChatBubble(
              text: message.text,
              mine: mine,
              time: ChatViewModel.timeLabel(message),
              author: mine ? null : ChatViewModel.authorLabel(message),
              pending: message.isPending,
            );
            final day = vm.dayLabelAt(position);
            return KeyedSubtree(
              key: ValueKey(message.id),
              child: day == null
                  ? bubble
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ChatDateSeparator(label: day),
                        bubble,
                      ],
                    ),
            );
          },
        );
    }
  }
}
