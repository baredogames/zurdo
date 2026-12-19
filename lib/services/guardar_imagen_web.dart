import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Web: descarga la imagen como archivo.
Future<void> guardarImagen(Uint8List bytes, String nombre, String mime) => _descargar(bytes, nombre, mime);

/// Web: descarga el vídeo como archivo.
Future<void> guardarVideo(Uint8List bytes, String nombre, String mime) => _descargar(bytes, nombre, mime);

Future<void> _descargar(Uint8List bytes, String nombre, String mime) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = nombre
    ..style.display = 'none';
  web.document.body!.append(a);
  a.click();
  a.remove();
  // Se libera un poco después para no cortar la descarga.
  await Future<void>.delayed(const Duration(seconds: 2));
  web.URL.revokeObjectURL(url);
}
