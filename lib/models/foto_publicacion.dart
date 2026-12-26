import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// Una foto en la pantalla de publicar: nueva (elegida o editada, sin subir) o, al
/// editar una publicación, una que ya estaba subida.
class FotoPublicacion {
  const FotoPublicacion.nueva(XFile this.archivo, Uint8List this.bytes) : url = null;
  const FotoPublicacion.subida(String this.url)
      : archivo = null,
        bytes = null;

  final String? url;
  final XFile? archivo;
  final Uint8List? bytes;
}
