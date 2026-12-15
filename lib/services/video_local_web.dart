import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

/// Web: el vídeo elegido es un «blob:» del navegador; se reproduce como una URL.
VideoPlayerController videoLocal(XFile file) => VideoPlayerController.networkUrl(Uri.parse(file.path));

/// Web: el navegador no da acceso al archivo, así que se suben sus bytes.
Future<void> subirVideo(Reference ref, XFile file, SettableMetadata metadata) async {
  await ref.putData(await file.readAsBytes(), metadata);
}
