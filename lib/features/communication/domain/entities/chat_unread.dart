import 'chat_message.dart';

/// Mensajes del chat que el usuario todavía no ha visto, para mostrar el
/// número en el ícono del chat (HU-5.1). Son funciones puras para poder
/// probarlas sin Firestore.
abstract final class ChatUnread {
  /// Cuántos mensajes de [messages] envió otra persona después de
  /// [lastRead], la última vez que [userId] abrió el chat. Si nunca lo ha
  /// abierto, cuentan todos los de la otra persona. Los que todavía no
  /// tienen fecha del servidor son los que se están enviando, así que no
  /// cuentan.
  static int count(
    Iterable<ChatMessage> messages, {
    required String userId,
    required DateTime? lastRead,
  }) => messages.where((message) {
    final sentAt = message.sentAt;
    if (message.authorId == userId || sentAt == null) return false;
    return lastRead == null || sentAt.isAfter(lastRead);
  }).length;

  /// Texto del número, con "9+" a partir de diez. Vacío si no hay.
  static String label(int unread) => switch (unread) {
    <= 0 => '',
    > 9 => '9+',
    _ => '$unread',
  };
}
