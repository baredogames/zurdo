import 'dart:js_interop';

import 'package:image_picker/image_picker.dart';
import 'package:web/web.dart' as web;

import 'compartir.dart';
import 'enlaces.dart';

/// Misma caché que usa web/compartir-sw.js.
const _cache = 'zurdo-compartido';

/// Web (PWA instalada): el service worker web/compartir-sw.js recibe el envío del
/// menú «Compartir», guarda las fotos en la caché y redirige a /?compartir=1&title=…
Future<void> escuchar(void Function(Compartido) recibir) async {
  final q = Uri.base.queryParameters;
  if (!q.containsKey('compartir')) return;
  final imagenes = <XFile>[];
  try {
    final caches = web.window.caches;
    final cache = await caches.open(_cache).toDart;
    final claves = (await cache.keys().toDart).toDart.map((r) => r.url).toList()..sort();
    for (final (i, url) in claves.indexed) {
      final res = await cache.match(url.toJS).toDart;
      if (res == null) continue;
      final tipo = res.headers.get('content-type') ?? 'image/jpeg';
      final bytes = (await res.arrayBuffer().toDart).toDart.asUint8List();
      // La extensión decide el tipo con el que se sube la foto.
      imagenes.add(XFile.fromData(bytes, mimeType: tipo, name: 'compartida$i.${_extension(tipo)}'));
    }
    await caches.delete(_cache).toDart;
  } catch (_) {
    // Sin caché (navegador sin service worker): seguimos con el texto.
  }
  recibir(Compartido.desde(titulo: q['title'], texto: q['text'], url: q['url'], imagenes: imagenes));
}

String _extension(String tipo) => switch (tipo) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      'image/gif' => 'gif',
      'image/heic' || 'image/heif' => 'heic',
      _ => 'jpg',
    };

/// Quita ?compartir=… de la barra, para que al recargar no se vuelva a abrir.
void terminado() => limpiarDireccion();
