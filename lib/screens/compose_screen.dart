import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../services/compartir.dart';
import '../services/video_local_io.dart' if (dart.library.js_interop) '../services/video_local_web.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/link_card.dart';
import '../widgets/post_video.dart';

class ComposeScreen extends StatefulWidget {
  const ComposeScreen({super.key, this.compartido});

  /// Texto, enlace y fotos que llegan desde el menú «Compartir» de otra app.
  final Compartido? compartido;

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  final _service = ZurdoService.instance;
  final _text = TextEditingController();
  final _images = <XFile>[];
  final _previews = <Uint8List>[];
  XFile? _video;
  VideoPlayerController? _videoCtrl;
  String? _link;
  String? _credit;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    final c = widget.compartido;
    if (c != null) {
      _text.text = c.texto;
      _link = c.enlace;
      if (c.imagenes.isNotEmpty) _cargarCompartidas(c.imagenes);
      if (c.video case final v?) WidgetsBinding.instance.addPostFrameCallback((_) => _ponerVideo(v));
    }
  }

  /// Las fotos compartidas no pasan por el selector (que las reduce): las que
  /// superan el límite de subida se descartan avisando.
  Future<void> _cargarCompartidas(List<XFile> fotos) async {
    final validas = <XFile>[];
    final bytes = <Uint8List>[];
    var descartadas = 0;
    for (final f in fotos) {
      try {
        final b = await f.readAsBytes();
        if (b.length > ZurdoService.maxImageBytes) {
          descartadas++;
        } else {
          validas.add(f);
          bytes.add(b);
        }
      } catch (_) {
        descartadas++;
      }
    }
    if (!mounted) return;
    setState(() {
      _images.addAll(validas);
      _previews.addAll(bytes);
    });
    if (descartadas > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(descartadas == 1
              ? 'Una foto no se ha añadido: no se pudo abrir o pasa de 5 MB'
              : '$descartadas fotos no se han añadido: no se pudieron abrir o pasan de 5 MB')));
    }
  }

  @override
  void dispose() {
    _videoCtrl?.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _addPhotos() async {
    final picked = await _service.pickImages(limit: ZurdoService.maxImages - _images.length);
    if (picked.isEmpty) return;
    final bytes = await Future.wait(picked.map((f) => f.readAsBytes()));
    setState(() {
      _images.addAll(picked);
      _previews.addAll(bytes);
    });
  }

  Future<void> _addVideo() async {
    final file = await _service.pickVideo();
    if (file != null) await _ponerVideo(file);
  }

  /// Comprueba tamaño y duración y muestra el vídeo (elegido o compartido).
  Future<void> _ponerVideo(XFile file) async {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    if (await file.length() > ZurdoService.maxVideoBytes) {
      m.showSnackBar(const SnackBar(
          content: Text('El vídeo es demasiado grande (máx. ${ZurdoService.maxVideoMb} MB)')));
      return;
    }
    final ctrl = videoLocal(file);
    try {
      await ctrl.initialize();
    } catch (_) {
      await ctrl.dispose();
      m.showSnackBar(const SnackBar(content: Text('No se pudo abrir ese vídeo. Prueba con un MP4')));
      return;
    }
    // Margen de 1 segundo: algunos móviles redondean la duración hacia arriba.
    if (ctrl.value.duration > ZurdoService.maxVideoDuration + const Duration(seconds: 1)) {
      await ctrl.dispose();
      m.showSnackBar(const SnackBar(content: Text('El vídeo dura más de 1 minuto. Recórtalo y vuelve a probar')));
      return;
    }
    if (!mounted) return ctrl.dispose();
    final old = _videoCtrl;
    setState(() {
      _video = file;
      _videoCtrl = ctrl;
    });
    _disposeLater(old);
  }

  /// El reproductor viejo se cierra después de redibujar, cuando ya no se muestra.
  void _disposeLater(VideoPlayerController? c) {
    if (c != null) WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
  }

  void _removeVideo() {
    final old = _videoCtrl;
    setState(() {
      _video = null;
      _videoCtrl = null;
    });
    _disposeLater(old);
  }

  void _removePhoto(int i) => setState(() {
        _images.removeAt(i);
        _previews.removeAt(i);
      });

  Future<void> _editLink() async {
    final url = TextEditingController(text: _link ?? '');
    final credit = TextEditingController(text: _credit ?? '');
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Añadir enlace'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: url,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'Enlace',
                hintText: 'https://x.com/... o youtube.com/...',
                errorText: error,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: credit,
              maxLength: 80,
              decoration: const InputDecoration(
                labelText: 'Autor original (opcional)',
                hintText: '@usuaria',
                helperText: 'Para dar el mérito a quien lo publicó',
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
              onPressed: () {
                try {
                  ZurdoService.normalizeLink(url.text);
                  Navigator.pop(ctx, true);
                } catch (e) {
                  setD(() => error = '$e');
                }
              },
              child: const Text('Añadir'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      setState(() {
        _link = ZurdoService.normalizeLink(url.text);
        _credit = credit.text.trim().isEmpty ? null : credit.text.trim();
      });
    }
  }

  Future<void> _publicar() async {
    setState(() => _enviando = true);
    try {
      await _videoCtrl?.pause();
      await _service.publish(
          text: _text.text, images: _images, video: _video, link: _link, linkCredit: _credit);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        setState(() => _enviando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final max = _service.maxCharsPublicar;
    final len = _text.text.trim().length;
    final remaining = max - len;
    final color = remaining < 0
        ? ZColors.rojo
        : remaining <= 20
            ? const Color(0xFFB8860B)
            : ZColors.morado;
    final hasContent = len > 0 || _images.isNotEmpty || _video != null || _link != null;
    final canPost = hasContent && remaining >= 0 && !_enviando;
    // Fotos o vídeo: una cosa u otra.
    final canAddPhoto = _images.length < ZurdoService.maxImages && _video == null && !_enviando;
    final canAddVideo = _images.isEmpty && _video == null && !_enviando;

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 100,
        leading: TextButton(
          onPressed: _enviando ? null : () => Navigator.of(context).pop(),
          child: Text('Cancelar', style: TextStyle(color: ZColors.tinta, fontSize: 16)),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: canPost ? _publicar : null,
              style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
              child: _enviando
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Publicar'),
            ),
          ),
        ],
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              TextField(
                controller: _text,
                autofocus: true,
                maxLines: null,
                minLines: 4,
                style: const TextStyle(fontSize: 19, height: 1.4),
                decoration: const InputDecoration(
                  hintText: '¿Qué está pasando?',
                  border: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
              if (_previews.isNotEmpty)
                SizedBox(
                  height: 120,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _previews.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => Stack(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(_previews[i], width: 120, height: 120, fit: BoxFit.cover),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: IconButton.filled(
                          style: IconButton.styleFrom(backgroundColor: Colors.black54, minimumSize: const Size(32, 32)),
                          padding: EdgeInsets.zero,
                          iconSize: 18,
                          tooltip: 'Quitar foto',
                          onPressed: _enviando ? null : () => _removePhoto(i),
                          icon: const Icon(Icons.close, color: Colors.white),
                        ),
                      ),
                    ]),
                  ),
                ),
              if (_videoCtrl != null) ...[
                const SizedBox(height: 4),
                Stack(children: [
                  VideoBox(controller: _videoCtrl),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: Colors.black54, minimumSize: const Size(32, 32)),
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      tooltip: 'Quitar vídeo',
                      onPressed: _enviando ? null : _removeVideo,
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ),
                ]),
                if (_enviando)
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Subiendo el vídeo… puede tardar un poco',
                        style: TextStyle(color: ZColors.gris)),
                  ),
              ],
              if (_link != null) ...[
                const SizedBox(height: 12),
                LinkCard(
                  url: _link!,
                  credit: _credit,
                  onTap: _enviando ? null : _editLink,
                  onRemove: _enviando ? null : () => setState(() => _link = _credit = null),
                ),
              ],
            ]),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              IconButton(
                tooltip: 'Añadir fotos',
                onPressed: canAddPhoto ? _addPhotos : null,
                icon: Icon(Icons.image_outlined, color: ZColors.morado),
              ),
              IconButton(
                tooltip: 'Añadir vídeo (máx. 1 minuto y ${ZurdoService.maxVideoMb} MB)',
                onPressed: canAddVideo ? _addVideo : null,
                icon: Icon(Icons.videocam_outlined, color: ZColors.morado),
              ),
              IconButton(
                tooltip: 'Añadir enlace',
                onPressed: _enviando ? null : _editLink,
                icon: Icon(Icons.link, color: ZColors.morado),
              ),
              const Spacer(),
              Text('$remaining', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
              const SizedBox(width: 10),
              SizedBox(
                width: 100,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: (len / max).clamp(0.0, 1.0),
                    minHeight: 6,
                    color: color,
                    backgroundColor: ZColors.linea,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ]),
          ),
        ]),
      ),
    );
  }
}
