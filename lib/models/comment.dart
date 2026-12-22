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
    this.replyToId,
    this.replyToHandle,
    this.likeCount = 0,
    this.editedAt,
  });

  final String id;
  final String authorId;
  final String authorName;
  final String authorHandle;
  final String text;
  final DateTime createdAt;

  /// Comentario al que responde (null si responde a la publicación).
  final String? parentId;
  final String? replyToId;
  final String? replyToHandle;
  final int likeCount;

  /// Última vez que el autor editó el texto (null si nunca se ha editado).
  final DateTime? editedAt;
  bool get editado => editedAt != null;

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
      replyToId: d['replyToId'] as String?,
      replyToHandle: d['replyToHandle'] as String?,
      likeCount: (d['likeCount'] as num?)?.toInt() ?? 0,
      editedAt: d.containsKey('editedAt') ? (d['editedAt'] as Timestamp?)?.toDate() ?? DateTime.now() : null,
    );
  }
}
