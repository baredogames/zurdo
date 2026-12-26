import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../models/encuesta.dart';
import '../models/foto_publicacion.dart';
import '../models/post.dart';
import '../services/compartir.dart';
import '../services/video_local_io.dart' if (dart.library.js_interop) '../services/video_local_web.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/editor_encuesta.dart';
import '../widgets/link_card.dart';
import '../widgets/post_video.dart';
import 'editor_foto_screen.dart';

class ComposeScreen extends StatefulWidget {
  const ComposeScreen({super.key, this.compartido, this.editar});

  /// Texto, enlace y fotos que llegan desde el menú «Compartir» de otra app.
  final Compartido? compartido;

  /// Publicación mía que se edita: solo cambian el texto y las fotos. Null al publicar.
  final Post? editar;

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  final _service = ZurdoService.instance;
  final _text = TextEditingController();
  final _fotos = <FotoPublicacion>[];
  XFile? _video;
  VideoPlayerController? _videoCtrl;
  String? _link;
  String? _credit;
  EncuestaNueva? _encuesta;
  bool _enviando = false;

  /// Foto que se está descargando o editando.
  FotoPublicacion? _abriendo;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    if (widget.editar case final p?) {
      _text.text = p.text;
      _fotos.addAll(p.imageUrls.map(FotoPublicacion.subida));
    }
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
    final validas = <FotoPublicacion>[];
    var descartadas = 0;
    for (final f in fotos) {
      try {
        final b = await f.readAsBytes();
        if (b.length > ZurdoService.maxImageBytes) {
          descartadas++;
        } else {
          validas.add(FotoPublicacion.nueva(f, b));
        }
      } catch (_) {
        descartadas++;
      }
    }
    if (!mounted) return;
    setState(() => _fotos.addAll(validas));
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
    final picked = await _service.pickImages(limit: ZurdoService.maxImages - _fotos.length);
    if (picked.isEmpty) return;
    final nuevas = await Future.wait(
        picked.map((f) async => FotoPublicacion.nueva(f, await f.readAsBytes())));
    if (mounted) setState(() => _fotos.addAll(nuevas));
  }

  /// Texto, dibujo y recorte sobre la foto [i]. Una ya publicada se descarga antes.
  Future<void> _editarFoto(int i) async {
    final foto = _fotos[i];
    final m = ScaffoldMessenger.of(context);
    try {
      setState(() => _abriendo = foto);
      final original = foto.bytes ?? await _service.descargarFoto(foto.url!);
      if (!mounted) return;
      final jpg = await editarFoto(context, original);
      if (jpg == null || !mounted) return;
      _sustituir(foto, FotoPublicacion.nueva(XFile.fromData(jpg, name: 'foto.jpg', mimeType: 'image/jpeg'), jpg));
    } catch (e) {
      debugPrint('Editar foto: $e');
      m.showSnackBar(const SnackBar(content: Text('No se pudo abrir la foto. Inténtalo de nuevo')));
    } finally {
      if (mounted) setState(() => _abriendo = null);
    }
  }

  Future<void> _cambiarFoto(int i) async {
    final foto = _fotos[i];
    final nueva = await _service.pickImage();
    if (nueva == null) return;
    final bytes = await nueva.readAsBytes();
    if (mounted) _sustituir(foto, FotoPublicacion.nueva(nueva, bytes));
  }

  void _sustituir(FotoPublicacion antes, FotoPublicacion nueva) {
    final i = _fotos.indexOf(antes);
    if (i >= 0) setState(() => _fotos[i] = nueva);
  }

  Future<void> _menuFoto(int i) async {
    final accion = await showModalBottomSheet<VoidCallback>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Editar foto'),
            subtitle: const Text('Texto, dibujo y recorte'),
            onTap: () => Navigator.pop(ctx, () => _editarFoto(i)),
          ),
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: const Text('Cambiar por otra'),
            onTap: () => Navigator.pop(ctx, () => _cambiarFoto(i)),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Quitar foto'),
            onTap: () => Navigator.pop(ctx, () => _removePhoto(i)),
          ),
        ]),
      ),
    );
    if (mounted) accion?.call();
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

  void _removePhoto(int i) => setState(() => _fotos.removeAt(i));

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
      if (widget.editar case final p?) {
        await _service.editPost(p, _text.text, fotos: _fotos);
      } else {
        await _service.publish(
            text: _text.text,
            images: [for (final f in _fotos) f.archivo!],
            video: _video,
            link: _link,
            linkCredit: _credit,
            encuesta: _encuesta);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      debugPrint('Publicar: $e');
      if (mounted) {
        final texto = widget.editar == null || e is ZurdoException ? '$e' : 'No se pudo guardar. Inténtalo de nuevo.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
        setState(() => _enviando = false);
      }
    }
  }

  Widget _miniatura(FotoPublicacion f) {
    if (f.bytes case final b?) return Image.memory(b, width: 120, height: 120, fit: BoxFit.cover);
    return Image.network(
      f.url!,
      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
      width: 120,
      height: 120,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
          width: 120,
          height: 120,
          color: ZColors.linea,
          child: Icon(Icons.broken_image_outlined, color: ZColors.gris)),
    );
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
    final editada = widget.editar;
    final hasContent = len > 0 ||
        _fotos.isNotEmpty ||
        _video != null ||
        _link != null ||
        (editada != null && (editada.videoUrl != null || editada.link != null || editada.quote != null));
    // Con encuesta hace falta la pregunta y todas las opciones.
    final encuestaLista = _encuesta == null || (len > 0 && _encuesta!.error == null);
    final canPost = hasContent && encuestaLista && remaining >= 0 && !_enviando && _abriendo == null;
    // Fotos o vídeo: una cosa u otra.
    final canAddPhoto = _fotos.length < ZurdoService.maxImages &&
        _video == null &&
        editada?.videoUrl == null &&
        !_enviando;
    final canAddVideo = _fotos.isEmpty && _video == null && !_enviando;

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
                  : Text(editada == null ? 'Publicar' : 'Guardar'),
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
              if (_encuesta != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: EditorEncuesta(
                    activo: !_enviando,
                    alCambiar: (e) => setState(() => _encuesta = e),
                    alQuitar: () => setState(() => _encuesta = null),
                  ),
                ),
              if (_fotos.isNotEmpty)
                SizedBox(
                  height: 120,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _fotos.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => Stack(children: [
                      GestureDetector(
                        onTap: _enviando || _abriendo != null ? null : () => _menuFoto(i),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: _miniatura(_fotos[i]),
                        ),
                      ),
                      Positioned(
                        bottom: 4,
                        right: 4,
                        child: IconButton.filled(
                          style: IconButton.styleFrom(backgroundColor: Colors.black54, minimumSize: const Size(32, 32)),
                          padding: EdgeInsets.zero,
                          iconSize: 18,
                          tooltip: 'Editar foto',
                          onPressed: _enviando || _abriendo != null ? null : () => _editarFoto(i),
                          icon: _abriendo == _fotos[i]
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.edit, color: Colors.white),
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: IconButton.filled(
                          style: IconButton.styleFrom(backgroundColor: Colors.black54, minimumSize: const Size(32, 32)),
                          padding: EdgeInsets.zero,
                          iconSize: 18,
                          tooltip: 'Quitar foto',
                          onPressed: _enviando || _abriendo != null ? null : () => _removePhoto(i),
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
              if (editada != null &&
                  (editada.videoUrl != null || editada.link != null || editada.quote != null))
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('El vídeo, el enlace o la publicación citada no se pueden cambiar.',
                      style: TextStyle(color: ZColors.gris, fontSize: 13)),
                ),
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
              if (editada == null)
                IconButton(
                  tooltip: 'Añadir vídeo (máx. 1 minuto y ${ZurdoService.maxVideoMb} MB)',
                  onPressed: canAddVideo ? _addVideo : null,
                  icon: Icon(Icons.videocam_outlined, color: ZColors.morado),
                ),
              if (editada == null)
                IconButton(
                  tooltip: 'Añadir enlace',
                  onPressed: _enviando ? null : _editLink,
                  icon: Icon(Icons.link, color: ZColors.morado),
                ),
              if (editada == null)
                IconButton(
                  tooltip: 'Añadir encuesta',
                  onPressed: _enviando || _encuesta != null
                      ? null
                      : () => setState(() => _encuesta = EditorEncuesta.vacia),
                  icon: Icon(Icons.poll_outlined, color: ZColors.morado),
                ),
              const Spacer(),
              Text('$remaining', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
              const SizedBox(width: 10),
              SizedBox(
                // Con cuatro botones, 100 no cabía en móviles de 360 dp.
                width: 56,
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
