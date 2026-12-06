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
  });

  final String id;
  final String authorId;
  final String authorName;
  final String authorHandle;
  final String text;
  final DateTime createdAt;
  final int likeCount;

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
    );
  }
}
