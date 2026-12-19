import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

import '../models/post.dart';
import 'enlaces.dart';
import 'guardar_imagen_io.dart' if (dart.library.js_interop) 'guardar_imagen_web.dart' as plataforma;

/// Una foto descargada, con su tipo y un nombre de archivo.
class _Foto {
  _Foto(this.bytes, this.mime, this.nombre);
  final Uint8List bytes;
  final String mime;
  final String nombre;
}

String _mimeDe(Uint8List b) {
  if (b.length > 3 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
  if (b.length > 3 && b[0] == 0x47 && b[1] == 0x49) return 'image/gif';
  if (b.length > 11 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) return 'image/webp';
  return 'image/jpeg';
}

String _ext(String mime) => switch (mime) {
      'image/png' => 'png',
      'image/gif' => 'gif',
      'image/webp' => 'webp',
      _ => 'jpg',
    };

Future<_Foto> _descargar(String url, String base) async {
  final r = await http.get(Uri.parse(url));
  if (r.statusCode != 200) throw 'No se pudo descargar la imagen (${r.statusCode})';
  final mime = _mimeDe(r.bodyBytes);
  return _Foto(r.bodyBytes, mime, '$base.${_ext(mime)}');
}

String _base(Post post, int i) =>
    'zurdo_${post.authorHandle}_${post.createdAt.millisecondsSinceEpoch}_${i + 1}';

/// Se toma el ScaffoldMessenger al principio, antes de cualquier espera: usar el context del botón
/// después de un await puede registrar dependencias en elementos ya retirados del árbol.
void _aviso(ScaffoldMessengerState? m, String texto) {
  if (m == null || !m.mounted) return;
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(texto)));
}

/// Guarda en el móvil (galería, álbum «Zurdo») o descarga en el navegador las fotos indicadas.
Future<void> guardarFotos(BuildContext context, List<String> urls, {required Post post, int? solo}) async {
  final m = ScaffoldMessenger.maybeOf(context);
  final indices = solo == null ? [for (var i = 0; i < urls.length; i++) i] : [solo];
  _aviso(m, indices.length == 1 ? 'Guardando foto…' : 'Guardando ${indices.length} fotos…');
  try {
    for (final i in indices) {
      final f = await _descargar(urls[i], _base(post, i));
      await plataforma.guardarImagen(f.bytes, f.nombre, f.mime);
    }
    _aviso(m, indices.length == 1 ? 'Foto guardada' : 'Fotos guardadas');
  } catch (e) {
    _aviso(m, 'No se pudo guardar: $e');
  }
}

/// Guarda en el móvil (galería, álbum «Zurdo») o descarga en el navegador el vídeo de la publicación.
Future<void> guardarVideo(BuildContext context, String url, {required Post post}) async {
  final m = ScaffoldMessenger.maybeOf(context);
  _aviso(m, 'Guardando vídeo…');
  try {
    final r = await http.get(Uri.parse(url));
    if (r.statusCode != 200) throw 'No se pudo descargar el vídeo (${r.statusCode})';
    final mime = (r.headers['content-type'] ?? 'video/mp4').split(';').first.trim();
    final ext = switch (mime) {
      'video/quicktime' => 'mov',
      'video/webm' => 'webm',
      'video/3gpp' => '3gp',
      'video/x-matroska' => 'mkv',
      _ => 'mp4',
    };
    final base = 'zurdo_${post.authorHandle}_${post.createdAt.millisecondsSinceEpoch}';
    await plataforma.guardarVideo(r.bodyBytes, '$base.$ext', mime.startsWith('video/') ? mime : 'video/mp4');
    _aviso(m, 'Vídeo guardado');
  } catch (e) {
    _aviso(m, 'No se pudo guardar: $e');
  }
}

/// Texto que acompaña a la publicación al compartirla en otras redes.
String textoParaCompartir(Post post) {
  final original = post.isPlainRepost ? post.quote! : null;
  final quien = original?.authorHandle ?? post.authorHandle;
  final texto = original?.text ?? post.text;
  final partes = <String>[
    if (texto.isNotEmpty) texto,
    if (post.link != null && !texto.contains(post.link!)) post.link!,
    '— @$quien en Zurdo · $zurdoWeb',
  ];
  return partes.join('\n\n');
}

/// Abre el menú de compartir del sistema (WhatsApp, Telegram, X…) con el texto y las fotos.
Future<void> compartirFuera(BuildContext context, {required Post post, int? soloFoto}) async {
  final m = ScaffoldMessenger.maybeOf(context);
  final box = context.findRenderObject() as RenderBox?;
  final origen = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  final texto = textoParaCompartir(post);
  final urls = post.imageUrls.isNotEmpty
      ? post.imageUrls
      : [if (post.quote?.imageUrl != null) post.quote!.imageUrl!];
  final indices = soloFoto == null ? [for (var i = 0; i < urls.length; i++) i] : [soloFoto];
  final archivos = <XFile>[];
  if (indices.isNotEmpty) _aviso(m, 'Preparando…');
  try {
    for (final i in indices) {
      final f = await _descargar(urls[i], _base(post, i));
      archivos.add(XFile.fromData(f.bytes, mimeType: f.mime, name: f.nombre));
    }
  } catch (_) {
    // Si las fotos no se pueden descargar (p. ej. falta CORS en la web), se comparte solo el texto.
    archivos.clear();
  }
  if (m != null && m.mounted) m.hideCurrentSnackBar();
  try {
    try {
      await SharePlus.instance.share(ShareParams(
        text: texto,
        files: archivos.isEmpty ? null : archivos,
        sharePositionOrigin: origen,
      ));
    } catch (_) {
      if (archivos.isEmpty) rethrow;
      // Algunos navegadores no comparten archivos: se intenta solo con el texto.
      await SharePlus.instance.share(ShareParams(text: texto, sharePositionOrigin: origen));
    }
  } catch (_) {
    // Navegadores sin «compartir» (p. ej. Chrome de escritorio): se copia el texto.
    await Clipboard.setData(ClipboardData(text: texto));
    _aviso(m, 'Texto copiado. Pégalo donde quieras compartirlo');
  }
}

/// Compartir un perfil: copiar su enlace o abrir el menú de compartir del sistema.
Future<void> compartirPerfil(BuildContext context,
    {required String name, required String handle, required bool esMio}) async {
  final m = ScaffoldMessenger.maybeOf(context);
  final box = context.findRenderObject() as RenderBox?;
  final origen = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  final enlace = enlacePerfil(handle);
  final texto = esMio ? 'Sígueme en Zurdo: $enlace' : '$name (@$handle) en Zurdo: $enlace';

  Future<void> copiar() async {
    try {
      await Clipboard.setData(ClipboardData(text: enlace));
      _aviso(m, 'Enlace copiado. Pégalo donde quieras compartirlo');
    } catch (_) {
      _aviso(m, 'No se pudo copiar. El enlace es $enlace');
    }
  }

  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.link),
          title: const Text('Copiar enlace del perfil'),
          subtitle: Text(enlace.replaceFirst('https://', '')),
          onTap: () {
            Navigator.pop(ctx);
            copiar();
          },
        ),
        ListTile(
          leading: const Icon(Icons.share_outlined),
          title: const Text('Compartir en otras redes'),
          onTap: () async {
            Navigator.pop(ctx);
            try {
              // Se llama justo al tocar: los navegadores lo exigen.
              await SharePlus.instance.share(ShareParams(text: texto, sharePositionOrigin: origen));
            } catch (_) {
              // Navegadores sin «compartir»: se copia el enlace.
              await copiar();
            }
          },
        ),
      ]),
    ),
  );
}
