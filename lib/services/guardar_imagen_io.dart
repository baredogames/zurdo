import 'dart:io';
import 'dart:typed_data';

import 'package:gal/gal.dart';

/// Android: guarda la imagen en la galería, en el álbum «Zurdo».
Future<void> guardarImagen(Uint8List bytes, String nombre, String mime) async {
  await _permiso();
  final sinExtension = nombre.contains('.') ? nombre.substring(0, nombre.lastIndexOf('.')) : nombre;
  await Gal.putImageBytes(bytes, album: 'Zurdo', name: sinExtension);
}

/// Android: guarda el vídeo en la galería, en el álbum «Zurdo».
Future<void> guardarVideo(Uint8List bytes, String nombre, String mime) async {
  await _permiso();
  // Gal necesita un archivo: se escribe en la caché de la app y se borra después.
  final tmp = File('${Directory.systemTemp.path}/$nombre');
  await tmp.writeAsBytes(bytes, flush: true);
  try {
    await Gal.putVideo(tmp.path, album: 'Zurdo');
  } finally {
    if (await tmp.exists()) await tmp.delete();
  }
}

Future<void> _permiso() async {
  if (!await Gal.hasAccess(toAlbum: true)) {
    if (!await Gal.requestAccess(toAlbum: true)) {
      throw 'sin permiso para guardar en la galería';
    }
  }
}
