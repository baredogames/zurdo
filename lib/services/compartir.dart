import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import 'compartir_io.dart' if (dart.library.js_interop) 'compartir_web.dart' as plataforma;
import 'zurdo_service.dart';

/// Lo que otra app (X, WhatsApp, el navegador…) ha compartido con Zurdo desde el
/// menú «Compartir» del sistema. Se abre en el editor de nueva publicación.
class Compartido {
  const Compartido({this.texto = '', this.enlace, this.imagenes = const [], this.video});

  final String texto;
  final String? enlace;
  final List<XFile> imagenes;

  /// Solo si no llegan fotos: una publicación lleva fotos o un vídeo.
  final XFile? video;

  bool get vacio => texto.isEmpty && enlace == null && imagenes.isEmpty && video == null;

  /// Ordena lo recibido: el primer enlace va a la tarjeta de enlace y sale del
  /// texto; el título solo se usa si no llega nada más (suele ser el de la página).
  factory Compartido.desde({
    String? titulo,
    String? texto,
    String? url,
    List<XFile> imagenes = const [],
    XFile? video,
  }) {
    var t = (texto ?? '').trim();
    var u = (url ?? '').trim();
    if (u.isEmpty) u = _urlRe.firstMatch(t)?.group(0) ?? '';
    if (u.isNotEmpty) t = _limpiar(t.replaceAll(u, ''));
    if (t.isEmpty && u.isEmpty) t = (titulo ?? '').trim();
    String? enlace;
    try {
      enlace = ZurdoService.normalizeLink(u);
    } catch (_) {
      // Un enlace raro o demasiado largo se queda en el texto, tal cual.
      t = _limpiar('$t $u');
    }
    return Compartido(
      texto: t,
      enlace: enlace,
      imagenes: imagenes.take(ZurdoService.maxImages).toList(),
      video: imagenes.isEmpty ? video : null,
    );
  }

  static final _urlRe = RegExp(r'https?://[^\s]+', caseSensitive: false);

  static String _limpiar(String s) =>
      s.replaceAll(RegExp(r'[ \t]{2,}'), ' ').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// Contenido compartido que aún no se ha abierto en el editor. Se guarda hasta
/// que la persona entra en su cuenta (o la crea) y lo recoge HomeScreen.
final compartidoPendiente = ValueNotifier<Compartido?>(null);

/// Se llama al arrancar: recoge lo compartido al abrir la app y, en Android,
/// lo que llegue después con la app ya abierta.
void escucharCompartidos() {
  plataforma.escuchar((c) {
    if (!c.vacio) compartidoPendiente.value = c;
  });
}

/// Se llama cuando el editor ya ha recogido el contenido.
void compartidoAbierto() => plataforma.terminado();
