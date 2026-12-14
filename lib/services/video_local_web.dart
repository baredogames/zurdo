import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

/// Web: el vídeo elegido es un «blob:» del navegador; se reproduce como una URL.
VideoPlayerController videoLocal(XFile file) => VideoPlayerController.networkUrl(Uri.parse(file.path));
