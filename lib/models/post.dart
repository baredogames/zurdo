import 'package:cloud_firestore/cloud_firestore.dart';

import 'encuesta.dart';

/// Lo que se comparte al hacer «Compartir»: una publicación o un comentario de otra persona.
class Quote {
  Quote({
    required this.postId,
    required this.authorId,
    required this.authorName,
    required this.authorHandle,
    required this.text,
    this.commentId,
    this.imageUrl,
  });

  /// Publicación original (si se comparte un comentario, la publicación donde está).
  final String postId;

  /// Comentario o respuesta compartido (null si se comparte la publicación).
  final String? commentId;
  final String authorId;
  final String authorName;
  final String authorHandle;
  final String text;

  /// Primera foto de la publicación original, para la vista previa.
  final String? imageUrl;

  bool get isComment => commentId != null;

  Map<String, dynamic> toMap() => {
        'postId': postId,
        if (commentId != null) 'commentId': commentId,
        'authorId': authorId,
        'authorName': authorName,
        'authorHandle': authorHandle,
        'text': text,
        if (imageUrl != null) 'imageUrl': imageUrl,
      };

  static Quote? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final postId = raw['postId'];
    if (postId is! String) return null;
    return Quote(
      postId: postId,
      commentId: raw['commentId'] as String?,
      authorId: raw['authorId'] as String? ?? '',
      authorName: raw['authorName'] as String? ?? '',
      authorHandle: raw['authorHandle'] as String? ?? '',
      text: raw['text'] as String? ?? '',
      imageUrl: raw['imageUrl'] as String?,
    );
  }
}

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
    this.videoUrl,
    this.link,
    this.linkCredit,
    this.official = false,
    this.verified = false,
    this.quote,
    this.editedAt,
    this.encuesta,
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

  /// Vídeo subido a Firebase Storage (uno como máximo, y no a la vez que fotos).
  final String? videoUrl;

  /// Enlace adjunto (a otra red, un vídeo, una noticia...).
  final String? link;

  /// Quién publicó originalmente el contenido enlazado, p. ej. "@fulana en X".
  final String? linkCredit;

  /// Publicación de una cuenta oficial de Zurdo.
  final bool official;

  /// Publicación de una cuenta verificada.
  final bool verified;

  /// Publicación o comentario que se comparte (como un retweet). Con texto propio, es una cita.
  final Quote? quote;

  /// Última vez que el autor editó el texto o las fotos (null si nunca se ha editado).
  final DateTime? editedAt;
  bool get editado => editedAt != null;

  /// Encuesta (null si no lleva). Una publicación con encuesta no se puede editar.
  final Encuesta? encuesta;

  /// Compartido sin añadir nada: solo muestra lo original.
  bool get isPlainRepost => quote != null && text.isEmpty && imageUrls.isEmpty && videoUrl == null && link == null;

  factory Post.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    // Mientras el servidor no confirma la hora, createdAt llega null.
    final creada = (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
    return Post(
      id: doc.id,
      authorId: d['authorId'] as String? ?? '',
      authorName: d['authorName'] as String? ?? '',
      authorHandle: d['authorHandle'] as String? ?? '',
      text: d['text'] as String? ?? '',
      createdAt: creada,
      likeCount: (d['likeCount'] as num?)?.toInt() ?? 0,
      commentCount: (d['commentCount'] as num?)?.toInt() ?? 0,
      imageUrls: (d['imageUrls'] as List?)?.whereType<String>().toList() ?? const [],
      videoUrl: d['videoUrl'] as String?,
      link: d['link'] as String?,
      linkCredit: d['linkCredit'] as String?,
      official: d['official'] as bool? ?? false,
      verified: d['verified'] as bool? ?? false,
      quote: Quote.fromMap(d['quote']),
      // Recién editado, editedAt llega null hasta que el servidor pone la hora;
      // si el campo ya existe, se da por editado.
      editedAt: d.containsKey('editedAt') ? (d['editedAt'] as Timestamp?)?.toDate() ?? DateTime.now() : null,
      encuesta: Encuesta.fromMap(d['encuesta'], creada),
    );
  }
}
