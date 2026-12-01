import '../entities/chat_access.dart';
import '../entities/chat_message.dart';

abstract interface class ChatRepository {
  /// Incidencia y residente activo de su vivienda cada vez que cambian, para
  /// decidir quién puede usar el chat. `null` si la incidencia no existe. Si
  /// falla, el stream emite un `ChatFailure`.
  Stream<ChatContext?> watchContext(String incidentId);

  /// Mensajes de la incidencia [incidentId], del más antiguo al más
  /// reciente, cada vez que alguien envía uno. Si falla, el stream emite un
  /// `ChatFailure`.
  Stream<List<ChatMessage>> watchMessages(String incidentId);

  /// Cuántos mensajes nuevos tiene [userId] en el chat de [incidentId], cada
  /// vez que cambia. Si falla, el stream emite un `ChatFailure`.
  Stream<int> watchUnreadCount({
    required String incidentId,
    required String userId,
  });

  /// Registra que [userId] acaba de ver el chat. Si falla no pasa nada: se
  /// vuelve a intentar la próxima vez.
  Future<void> markRead({required String incidentId, required String userId});

  /// Envía [text] como mensaje de [authorId]. Si no se puede, lanza un
  /// `ChatFailure`.
  Future<void> send({
    required String incidentId,
    required String authorId,
    required String text,
  });
}
