import 'package:cloud_firestore/cloud_firestore.dart';

/// Aviso que recibe un usuario: alguien comentó su publicación o empezó a seguirle.
class AppNotification {
  AppNotification({
    required this.id,
    required this.type,
    required this.fromId,
    required this.fromName,
    required this.fromHandle,
    required this.read,
    required this.createdAt,
    this.postId,
    this.text,
    this.reply = false,
  });

  final String id;
  final String type; // 'comment' o 'follow'
  final String fromId;
  final String fromName;
  final String fromHandle;
  final bool read;
  final DateTime createdAt;
  final String? postId;
  final String? text;

  /// true si es una respuesta a un comentario mío.
  final bool reply;

  factory AppNotification.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return AppNotification(
      id: doc.id,
      type: d['type'] as String? ?? '',
      fromId: d['fromId'] as String? ?? '',
      fromName: d['fromName'] as String? ?? '',
      fromHandle: d['fromHandle'] as String? ?? '',
      read: d['read'] as bool? ?? true,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      postId: d['postId'] as String?,
      text: d['text'] as String?,
      reply: d['reply'] as bool? ?? false,
    );
  }
}
