import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

/// Android: reproduce el vídeo elegido desde el archivo del móvil.
VideoPlayerController videoLocal(XFile file) => VideoPlayerController.file(File(file.path));

/// Android: sube el vídeo leyéndolo del archivo por partes, sin cargarlo entero en memoria.
Future<void> subirVideo(Reference ref, XFile file, SettableMetadata metadata) async {
  await ref.putFile(File(file.path), metadata);
}
