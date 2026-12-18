import 'dart:io' show Platform;

import 'package:image_picker/image_picker.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import 'compartir.dart';

final _imagenRe = RegExp(r'\.(jpe?g|png|webp|gif|heic|heif)$', caseSensitive: false);

/// Android: lo que llega por ACTION_SEND / ACTION_SEND_MULTIPLE (texto y fotos).
Future<void> escuchar(void Function(Compartido) recibir) async {
  if (!Platform.isAndroid) return;
  final api = ReceiveSharingIntent.instance;

  void procesar(List<SharedMediaFile> lista) {
    if (lista.isEmpty) return;
    final textos = <String>[];
    final imagenes = <XFile>[];
    for (final f in lista) {
      final esImagen = f.type == SharedMediaType.image ||
          (f.type == SharedMediaType.file && _imagenRe.hasMatch(f.path));
      if (esImagen) {
        imagenes.add(XFile(f.path, mimeType: f.mimeType));
      } else if (f.type == SharedMediaType.text || f.type == SharedMediaType.url) {
        textos.add(f.path);
      }
      if (f.message case final m? when m.trim().isNotEmpty) textos.add(m);
    }
    recibir(Compartido.desde(texto: textos.join('\n'), imagenes: imagenes));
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
