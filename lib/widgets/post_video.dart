import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/post.dart';
import '../services/exportar.dart';
import '../theme.dart';

/// Reproductor de vídeo con controles sencillos: tocar para reproducir o pausar,
/// barra de progreso y botón de sonido.
///
/// Para no gastar datos (ni dinero de Storage), el vídeo no se descarga hasta
/// que alguien toca el botón de reproducir.
class VideoBox extends StatefulWidget {
  const VideoBox({super.key, this.url, this.controller, this.autoplay = false, this.fullscreen = false})
      : assert(url != null || controller != null);

  /// Vídeo publicado (Firebase Storage).
  final String? url;

  /// Controlador ya creado (p. ej. el vídeo que se está preparando para publicar).
  /// Quien lo crea es quien lo cierra.
  final VideoPlayerController? controller;

  final bool autoplay;

  /// A pantalla completa: fondo negro y sin esquinas redondeadas.
  final bool fullscreen;

  @override
  State<VideoBox> createState() => _VideoBoxState();
}

class _VideoBoxState extends State<VideoBox> {
  VideoPlayerController? _c;
  bool _cargando = false;
  bool _error = false;

  bool get _propio => widget.controller == null;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _c = widget.controller!..addListener(_refresh);
    } else if (widget.autoplay) {
      _start();
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    if (_c != null) return _toggle();
    setState(() => _cargando = true);
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url!));
    try {
      await c.initialize();
      await c.setLooping(true);
      if (!mounted) return c.dispose();
      _c = c..addListener(_refresh);
      await c.play();
    } catch (_) {
      await c.dispose();
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _toggle() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    c.value.isPlaying ? c.pause() : c.play();
  }

  @override
  void dispose() {
    _c?.removeListener(_refresh);
    if (_propio) _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final listo = c != null && c.value.isInitialized;
    final ratio = listo && c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9;

    Widget contenido;
    if (_error) {
      contenido = const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.videocam_off_outlined, color: Colors.white70, size: 36),
          SizedBox(height: 6),
          Text('No se pudo cargar el vídeo', style: TextStyle(color: Colors.white70)),
        ]),
      );
    } else if (!listo) {
      contenido = Center(
        child: _cargando
            ? const CircularProgressIndicator(color: Colors.white)
            : const _BotonPlay(),
      );
    } else {
      contenido = Stack(fit: StackFit.expand, children: [
        Center(child: AspectRatio(aspectRatio: ratio, child: VideoPlayer(c))),
        if (!c.value.isPlaying) const Center(child: _BotonPlay()),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Row(children: [
            Expanded(
              child: VideoProgressIndicator(
                c,
                allowScrubbing: true,
                padding: const EdgeInsets.fromLTRB(10, 14, 4, 14),
                colors: const VideoProgressColors(
                    playedColor: ZColors.rojo, bufferedColor: Colors.white38, backgroundColor: Colors.white24),
              ),
            ),
            IconButton(
              tooltip: c.value.volume == 0 ? 'Activar sonido' : 'Silenciar',
              color: Colors.white,
              iconSize: 20,
              onPressed: () => c.setVolume(c.value.volume == 0 ? 1 : 0),
              icon: Icon(c.value.volume == 0 ? Icons.volume_off : Icons.volume_up),
            ),
          ]),
        ),
      ]);
    }

    final caja = GestureDetector(
      onTap: _error ? null : (listo ? _toggle : _start),
      child: Container(color: Colors.black, child: contenido),
    );

    if (widget.fullscreen) return caja;
    // En la lista se limita la altura para que un vídeo vertical no ocupe toda la pantalla.
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: AspectRatio(aspectRatio: ratio < 0.75 ? 0.75 : ratio, child: caja),
      ),
    );
  }
}

class _BotonPlay extends StatelessWidget {
  const _BotonPlay();

  @override
  Widget build(BuildContext context) => Container(
        width: 60,
        height: 60,
        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
      );
}

/// Vídeo a pantalla completa.
class VideoViewer extends StatelessWidget {
  const VideoViewer({super.key, required this.url, this.post});
  final String url;

  /// Si se indica, se muestra el botón para guardar el vídeo.
  final Post? post;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          actions: [
            if (post case final p?)
              IconButton(
                tooltip: 'Guardar vídeo',
                icon: const Icon(Icons.download),
                onPressed: () => guardarVideo(context, url, post: p),
              ),
          ],
        ),
        body: SafeArea(child: VideoBox(url: url, autoplay: true, fullscreen: true)),
      );
}

/// Vídeo dentro de una publicación, con botón para verlo a pantalla completa.
class PostVideo extends StatelessWidget {
  const PostVideo({super.key, required this.url, this.post});
  final String url;
  final Post? post;

  @override
  Widget build(BuildContext context) => Stack(children: [
        VideoBox(url: url),
        Positioned(
          top: 4,
          right: 4,
          child: IconButton(
            tooltip: 'Pantalla completa',
            style: IconButton.styleFrom(backgroundColor: Colors.black45, minimumSize: const Size(32, 32)),
            padding: EdgeInsets.zero,
            iconSize: 20,
            color: Colors.white,
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(fullscreenDialog: true, builder: (_) => VideoViewer(url: url, post: post))),
            icon: const Icon(Icons.fullscreen),
          ),
        ),
      ]);
}
