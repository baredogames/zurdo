import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

/// Android: reproduce el vídeo elegido desde el archivo del móvil.
VideoPlayerController videoLocal(XFile file) => VideoPlayerController.file(File(file.path));
