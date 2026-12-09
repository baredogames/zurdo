import 'package:cloud_firestore/cloud_firestore.dart';

class Comment {
  Comment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorHandle,
    required this.text,
    required this.createdAt,
    this.parentId,
    this.replyToHandle,
  });

  final String id;
  final String authorId;
  final String authorName;
  final String authorHandle;
  final String text;
  final DateTime createdAt;

  /// Comentario al que responde (null si responde directamente a la publicación).
  final String? parentId;

  /// @ de la persona a la que responde, para mostrar «Respondiendo a @…».
  final String? replyToHandle;

  bool get isReply => parentId != null;

  factory Comment.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return Comment(
      id: doc.id,
      authorId: d['authorId'] as String? ?? '',
      authorName: d['authorName'] as String? ?? '',
      authorHandle: d['authorHandle'] as String? ?? '',
      text: d['text'] as String? ?? '',
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      parentId: d['parentId'] as String?,
      replyToHandle: d['replyToHandle'] as String?,
    );
  }
}
