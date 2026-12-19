import 'dart:io' show Platform;

import 'package:image_picker/image_picker.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import 'compartir.dart';

final _imagenRe = RegExp(r'\.(jpe?g|png|webp|gif|heic|heif)$', caseSensitive: false);
final _videoRe = RegExp(r'\.(mp4|mov|webm|3gp|mkv|m4v)$', caseSensitive: false);

/// Android: lo que llega por ACTION_SEND / ACTION_SEND_MULTIPLE (texto, fotos y vídeos).
Future<void> escuchar(void Function(Compartido) recibir) async {
  if (!Platform.isAndroid) return;
  final api = ReceiveSharingIntent.instance;

  void procesar(List<SharedMediaFile> lista) {
    if (lista.isEmpty) return;
    final textos = <String>[];
    final imagenes = <XFile>[];
    XFile? video;
    for (final f in lista) {
      final esVideo = f.type == SharedMediaType.video ||
          (f.type == SharedMediaType.file && _videoRe.hasMatch(f.path));
      final esImagen = f.type == SharedMediaType.image ||
          (f.type == SharedMediaType.file && _imagenRe.hasMatch(f.path));
      if (esImagen) {
        imagenes.add(XFile(f.path, mimeType: f.mimeType));
      } else if (esVideo) {
        video ??= XFile(f.path, mimeType: f.mimeType);
      } else if (f.type == SharedMediaType.text || f.type == SharedMediaType.url) {
        textos.add(f.path);
      }
      if (f.message case final m? when m.trim().isNotEmpty) textos.add(m);
    }
    recibir(Compartido.desde(texto: textos.join('\n'), imagenes: imagenes, video: video));
  }

  // Con la app ya abierta (llega por onNewIntent).
  api.getMediaStream().listen(procesar, onError: (_) {});
  // Con la app cerrada: el intent con el que se abrió.
  try {
    procesar(await api.getInitialMedia());
  } catch (_) {}
}

/// Olvida el intent ya usado, para no volver a abrirlo si se recrea la pantalla.
void terminado() {
  if (Platform.isAndroid) ReceiveSharingIntent.instance.reset().catchError((_) {});
}
