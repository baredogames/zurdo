import 'package:cloud_firestore/cloud_firestore.dart';

/// Conversación privada entre dos usuarios que se siguen mutuamente.
/// El id es la pareja de uids ordenada y unida con «_», así solo hay una por pareja.
class Chat {
  Chat({
    required this.id,
    required this.members,
    required this.lastText,
    required this.lastFrom,
    required this.lastAt,
    required this.readAt,
  });

  final String id;
  final List<String> members;
  final String lastText;
  final String lastFrom;
  final DateTime lastAt;

  /// Cuándo leyó cada miembro la conversación por última vez.
  final Map<String, DateTime> readAt;

  String otherId(String me) => members.firstWhere((m) => m != me, orElse: () => me);

  /// Hay un mensaje del otro que todavía no he visto.
  bool unreadFor(String me) {
    if (lastFrom == me || lastFrom.isEmpty) return false;
    final r = readAt[me];
    return r == null || lastAt.isAfter(r);
  }

  factory Chat.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final read = <String, DateTime>{};
    final raw = d['readAt'];
    if (raw is Map) {
      raw.forEach((k, v) {
        // Mientras el servidor no confirma la hora, la damos por «ahora».
        read[k as String] = (v as Timestamp?)?.toDate() ?? DateTime.now();
      });
    }
    return Chat(
      id: doc.id,
      members: List<String>.from(d['members'] as List? ?? const []),
      lastText: d['lastText'] as String? ?? '',
      lastFrom: d['lastFrom'] as String? ?? '',
      lastAt: (d['lastAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      readAt: read,
    );
  }
}

/// Un mensaje dentro de una conversación.
class Message {
  Message({
    required this.id,
    required this.from,
    required this.text,
    required this.createdAt,
    this.imageUrl,
    this.eliminado = false,
  });

  /// Texto que queda en un mensaje eliminado para todos. Es también lo que ven las
  /// versiones antiguas de la app, que no conocen el campo «eliminado».
  static const textoEliminado = 'Mensaje eliminado';

  /// Texto que se guarda cuando se envía una foto sin escribir nada. Las versiones
  /// anteriores de la app, que no muestran fotos, enseñan al menos este aviso.
  static const soloFoto = '📷 Foto';

  final String id;
  final String from;
  final String text;
  final DateTime createdAt;

  /// Foto del mensaje, si la lleva.
  final String? imageUrl;

  /// El remitente lo eliminó para todos: ya no queda ni el texto ni la foto.
  final bool eliminado;

  /// Lo que escribió la persona (vacío si solo mandó una foto).
  String get visibleText => imageUrl != null && text == soloFoto ? '' : text;

  factory Message.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return Message(
      id: doc.id,
      from: d['from'] as String? ?? '',
      text: d['text'] as String? ?? '',
      imageUrl: d['imageUrl'] as String?,
      eliminado: d['eliminado'] == true,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}
