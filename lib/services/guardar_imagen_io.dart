import 'dart:typed_data';

import 'package:gal/gal.dart';

/// Android: guarda la imagen en la galería, en el álbum «Zurdo».
Future<void> guardarImagen(Uint8List bytes, String nombre, String mime) async {
  if (!await Gal.hasAccess(toAlbum: true)) {
    if (!await Gal.requestAccess(toAlbum: true)) {
      throw 'sin permiso para guardar en la galería';
    }
  }
  final sinExtension = nombre.contains('.') ? nombre.substring(0, nombre.lastIndexOf('.')) : nombre;
  await Gal.putImageBytes(bytes, album: 'Zurdo', name: sinExtension);
}
