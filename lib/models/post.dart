import 'package:cloud_firestore/cloud_firestore.dart';

class Post {
  Post({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorHandle,
    required this.text,
    required this.createdAt,
    required this.likeCount,
    this.commentCount = 0,
    this.imageUrls = const [],
    this.link,
    this.linkCredit,
    this.official = false,
  });

  final String id;
  final String authorId;
  final String authorName;
  final String authorHandle;
  final String text;
  final DateTime createdAt;
  final int likeCount;
  final int commentCount;

  /// Fotos subidas a Firebase Storage (máximo 4).
  final List<String> imageUrls;

  /// Enlace adjunto (a otra red, un vídeo, una noticia...).
  final String? link;

  /// Quién publicó originalmente el contenido enlazado, p. ej. "@fulana en X".
  final String? linkCredit;

  /// Publicación de una cuenta oficial de Zurdo.
  final bool official;

  factory Post.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return Post(
      id: doc.id,
      authorId: d['authorId'] as String? ?? '',
      authorName: d['authorName'] as String? ?? '',
      authorHandle: d['authorHandle'] as String? ?? '',
      text: d['text'] as String? ?? '',
      // Mientras el servidor no confirma la hora, createdAt llega null.
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      likeCount: (d['likeCount'] as num?)?.toInt() ?? 0,
      commentCount: (d['commentCount'] as num?)?.toInt() ?? 0,
      imageUrls: (d['imageUrls'] as List?)?.whereType<String>().toList() ?? const [],
      link: d['link'] as String?,
      linkCredit: d['linkCredit'] as String?,
      official: d['official'] as bool? ?? false,
    );
  }
}
