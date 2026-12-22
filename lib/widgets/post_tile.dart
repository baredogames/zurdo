import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/comment.dart';
import '../models/post.dart';
import 'acepto_normas.dart' show abrirWeb;
import 'editar_texto.dart';
import '../screens/post_screen.dart';
import '../screens/profile_screen.dart';
import '../services/exportar.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import 'link_card.dart';
import 'post_video.dart';

const _avatarColors = [ZColors.rojo, ZColors.moradoMarca, Color(0xFFB8860B), Color(0xFF2F6B5E)];

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.handle, this.radius = 22, this.photoUrl});
  final String name;
  final String handle;
  final double radius;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final color = _avatarColors[handle.hashCode.abs() % _avatarColors.length];
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final letter = Text(initial,
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: radius * 0.8));
    final url = photoUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: url == null
          ? letter
          : ClipOval(
              child: Image.network(
                url,
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                cacheWidth: (radius * 2 * MediaQuery.devicePixelRatioOf(context)).round(),
                errorBuilder: (_, __, ___) => letter,
              ),
            ),
    );
  }
}

/// Avatar que lee la foto actual del perfil (así las publicaciones antiguas también la muestran).
class UserAvatar extends StatefulWidget {
  const UserAvatar({super.key, required this.userId, required this.name, required this.handle, this.radius = 22});
  final String userId;
  final String name;
  final String handle;
  final double radius;

  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  late var _user = ZurdoService.instance.user(widget.userId);

  @override
  void didUpdateWidget(covariant UserAvatar old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId) _user = ZurdoService.instance.user(widget.userId);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: _user,
        builder: (context, snap) => Avatar(
          name: widget.name,
          handle: widget.handle,
          radius: widget.radius,
          photoUrl: snap.data?['photoUrl'] as String?,
        ),
      );
}

/// Insignia de cuenta oficial de Zurdo.
class OfficialBadge extends StatelessWidget {
  const OfficialBadge({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Cuenta oficial de Zurdo',
        child: Icon(Icons.verified, size: size, color: ZColors.morado),
      );
}

/// Insignia de cuenta verificada (gratis, tras revisar la solicitud).
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Cuenta verificada',
        child: Icon(Icons.verified, size: size, color: ZColors.amarilloOscuro),
      );
}

/// Insignia que corresponde a un perfil: oficial, verificada o ninguna.
Widget? badgeFor(Map<String, dynamic>? u, {double size = 16}) {
  if (u?['official'] == true) return OfficialBadge(size: size);
  if (ZurdoService.isVerified(u)) return VerifiedBadge(size: size);
  return null;
}

/// Pide confirmación y bloquea. Devuelve true si se bloqueó.
Future<bool> confirmBlock(BuildContext context, String userId, String handle) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('¿Bloquear a @$handle?'),
      content: const Text(
          'Dejarás de ver sus publicaciones y de seguirle. Puedes desbloquearle desde Ajustes.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Bloquear', style: TextStyle(color: ZColors.rojo)),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await ZurdoService.instance.block(userId);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Has bloqueado a @$handle')));
  }
  return true;
}

String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'ahora';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 24) return '${d.inHours} h';
  if (d.inDays < 7) return '${d.inDays} d';
  return '${t.day}/${t.month}/${t.year}';
}

/// Aviso para que las listas de publicaciones vuelvan arriba (al tocar otra vez «Inicio»).
class AvisoVolverArriba extends ChangeNotifier {
  void avisar() => notifyListeners();
}

/// Lista de publicaciones a partir de un stream.
///
/// Mientras se lee más abajo, las publicaciones nuevas no empujan la lista: esperan
/// y aparece «↑ Nuevas publicaciones». Al bajar más de una pantalla aparece «↑».
class PostList extends StatefulWidget {
  const PostList(
      {super.key, required this.stream, required this.emptyText, this.pinned, this.volverArriba});
  final Stream<List<Post>> stream;
  final String emptyText;

  /// Publicación fijada que va arriba del todo (cuenta oficial).
  final Stream<Post?>? pinned;

  /// Si avisa, la lista sube animada y muestra las publicaciones en espera.
  final AvisoVolverArriba? volverArriba;

  @override
  State<PostList> createState() => _PostListState();
}

class _PostListState extends State<PostList> {
  final _scroll = ScrollController();
  StreamSubscription<List<Post>>? _sub;
  Object? _error;

  /// Lo que se ve y lo último que llegó del servidor (incluye las nuevas en espera).
  List<Post>? _visibles;
  List<Post> _ultimas = const [];
  int _nuevas = 0;
  bool _verSubir = false;

  @override
  void initState() {
    super.initState();
    _escuchar();
    _scroll.addListener(_alDesplazar);
    widget.volverArriba?.addListener(_subir);
  }

  @override
  void didUpdateWidget(covariant PostList old) {
    super.didUpdateWidget(old);
    if (old.stream != widget.stream) {
      _visibles = null;
      _nuevas = 0;
      _escuchar();
    }
    if (old.volverArriba != widget.volverArriba) {
      old.volverArriba?.removeListener(_subir);
      widget.volverArriba?.addListener(_subir);
    }
  }

  @override
  void dispose() {
    widget.volverArriba?.removeListener(_subir);
    _sub?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _escuchar() {
    _sub?.cancel();
    _sub = widget.stream.listen(_llegan, onError: (Object e) {
      if (mounted) setState(() => _error = e);
    });
  }

  bool get _arriba => !_scroll.hasClients || _scroll.offset < 80;

  void _llegan(List<Post> posts) {
    if (!mounted) return;
    _ultimas = posts;
    final vis = _visibles;
    if (vis == null || _arriba) {
      setState(() {
        _error = null;
        _visibles = posts;
        _nuevas = 0;
      });
      return;
    }
    // Más abajo: las nuevas (de otras personas) esperan; el resto se actualiza
    // (likes, borradas…) sin mover la lista.
    final vistas = {for (final p in vis) p.id};
    final reciente = vis.isEmpty ? null : vis.first.createdAt;
    final uid = ZurdoService.instance.uid;
    final nuevas = {
      for (final p in posts)
        if (!vistas.contains(p.id) && p.authorId != uid && (reciente == null || p.createdAt.isAfter(reciente)))
          p.id
    };
    setState(() {
      _error = null;
      _visibles = posts.where((p) => !nuevas.contains(p.id)).toList();
      _nuevas = nuevas.length;
    });
  }

  void _mostrarNuevas() {
    if (_nuevas == 0) return;
    setState(() {
      _visibles = _ultimas;
      _nuevas = 0;
    });
  }

  void _alDesplazar() {
    final pos = _scroll.position;
    final ver = pos.pixels > pos.viewportDimension;
    if (ver != _verSubir) setState(() => _verSubir = ver);
    if (_arriba) _mostrarNuevas();
  }

  /// Sube animado y enseña lo nuevo.
  Future<void> _subir() async {
    _mostrarNuevas();
    if (!_scroll.hasClients || _scroll.offset == 0) return;
    await _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
  }

  /// La lista ya está en directo (Firestore): refrescar es enseñar las que esperan.
  Future<void> _refrescar() async {
    _mostrarNuevas();
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _visibles == null) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Error al cargar: $_error', textAlign: TextAlign.center)));
    }
    if (_visibles == null) return const Center(child: CircularProgressIndicator());
    return ValueListenableBuilder<Set<String>>(
      valueListenable: ZurdoService.instance.blocked,
      builder: (context, blocked, _) {
        final all = _visibles!.where((p) => !blocked.contains(p.authorId)).toList();
        final pinnedStream = widget.pinned;
        if (pinnedStream == null) return _conBotones(all, null);
        return StreamBuilder<Post?>(
          stream: pinnedStream,
          builder: (context, ps) => _conBotones(all, ps.data),
        );
      },
    );
  }

  Widget _conBotones(List<Post> all, Post? pin) => Stack(children: [
        Positioned.fill(child: _list(all, pin)),
        if (_nuevas > 0)
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  elevation: 3,
                ),
                onPressed: _subir,
                child: const Text('↑ Nuevas publicaciones', style: TextStyle(fontSize: 14)),
              ),
            ),
          ),
        if (_verSubir)
          Positioned(
            left: 16,
            bottom: 16 + MediaQuery.paddingOf(context).bottom,
            child: FloatingActionButton.small(
              heroTag: null,
              tooltip: 'Volver arriba',
              backgroundColor: ZColors.fondo,
              foregroundColor: ZColors.tinta,
              onPressed: _subir,
              child: const Text('↑', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            ),
          ),
      ]);

  Widget _list(List<Post> all, Post? pin) {
    final posts = pin == null ? all : [pin, ...all.where((p) => p.id != pin.id)];
    if (posts.isEmpty) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(widget.emptyText, textAlign: TextAlign.center, style: TextStyle(color: ZColors.gris))));
    }
    return RefreshIndicator(
      color: ZColors.rojo,
      onRefresh: _refrescar,
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: posts.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) => PostTile(post: posts[i], showPinned: pin != null && i == 0),
      ),
    );
  }
}

class PostTile extends StatelessWidget {
  const PostTile(
      {super.key, required this.post, this.showPinned = false, this.openOnTap = true, this.onComment});
  final Post post;
  final bool showPinned;

  /// En la lista, tocar la publicación abre sus comentarios. Dentro de esa pantalla, no.
  final bool openOnTap;

  /// Qué hacer al tocar el botón de comentar (por defecto, abrir la publicación).
  final VoidCallback? onComment;

  void _openPost(BuildContext context, {bool writeComment = false}) => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PostScreen(postId: post.id, writeComment: writeComment)));

  void _openProfile(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProfileScreen(userId: post.authorId, showBack: true)));

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    final mine = post.authorId == service.uid;
    final canPin = mine && post.official;
    // Si el texto lleva el mismo enlace que la tarjeta, no se repite: ya se ve abajo.
    final shownText = post.link == null ? post.text : post.text.replaceAll(post.link!, '').trim();
    return InkWell(
      onTap: openOnTap ? () => _openPost(context) : null,
      child: Container(
      color: showPinned ? ZColors.crema.withValues(alpha: 0.6) : null,
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
       if (showPinned)
        Padding(
          padding: EdgeInsets.only(left: 26, bottom: 6),
          child: Row(children: [
            Icon(Icons.push_pin, size: 14, color: ZColors.gris),
            SizedBox(width: 6),
            Text('Fijado por Zurdo', style: TextStyle(color: ZColors.gris, fontSize: 13)),
          ]),
        ),
       if (post.isPlainRepost)
        Padding(
          padding: const EdgeInsets.only(left: 26, bottom: 6),
          child: Row(children: [
            Icon(Icons.repeat, size: 15, color: ZColors.gris),
            const SizedBox(width: 6),
            Flexible(
              child: Text(mine ? 'Has compartido' : '${post.authorName} ha compartido',
                  overflow: TextOverflow.ellipsis, style: TextStyle(color: ZColors.gris, fontSize: 13)),
            ),
          ]),
        ),
       Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _openProfile(context),
            child: UserAvatar(userId: post.authorId, name: post.authorName, handle: post.authorHandle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(post.authorName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  if (post.official)
                    ...[const SizedBox(width: 3), const OfficialBadge()]
                  else if (post.verified)
                    ...[const SizedBox(width: 3), const VerifiedBadge()],
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                        '@${post.authorHandle} · ${timeAgo(post.createdAt)}${post.editado ? ' · Editado' : ''}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: ZColors.gris)),
                  ),
                ]),
                const SizedBox(height: 4),
                if (shownText.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    // En el feed, los posts largos salen recortados con «Mostrar más».
                    child: openOnTap
                        ? _TextoRecortable(texto: shownText)
                        : Text(shownText, style: const TextStyle(fontSize: 15, height: 1.35)),
                  ),
                if (post.imageUrls.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 12),
                    child: PostImages(urls: post.imageUrls, post: post),
                  ),
                if (post.videoUrl != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 12),
                    child: PostVideo(url: post.videoUrl!, post: post),
                  ),
                if (post.link != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 12),
                    child: LinkCard(url: post.link!, credit: post.linkCredit, onTap: () => abrirWeb(post.link!)),
                  ),
                if (post.quote != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 12),
                    child: QuoteCard(quote: post.quote!),
                  ),
                Row(children: [
                  StreamBuilder<bool>(
                    stream: service.isLiked(post.id),
                    builder: (context, snap) {
                      final liked = snap.data ?? false;
                      return TextButton.icon(
                        onPressed: () => service.toggleLike(post.id),
                        style: TextButton.styleFrom(
                            foregroundColor: liked ? ZColors.rojo : ZColors.gris,
                            padding: const EdgeInsets.symmetric(horizontal: 4)),
                        icon: Icon(liked ? Icons.favorite : Icons.favorite_border, size: 20),
                        label: Text('${post.likeCount}'),
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                  TextButton.icon(
                    onPressed: onComment ?? () => _openPost(context, writeComment: true),
                    style: TextButton.styleFrom(
                        foregroundColor: ZColors.gris, padding: const EdgeInsets.symmetric(horizontal: 4)),
                    icon: const Icon(Icons.chat_bubble_outline, size: 19),
                    label: Text('${post.commentCount}'),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    tooltip: 'Compartir',
                    visualDensity: VisualDensity.compact,
                    color: ZColors.gris,
                    onPressed: () => compartir(context, post: post),
                    icon: const Icon(Icons.repeat, size: 21),
                  ),
                  Builder(
                    builder: (btn) => IconButton(
                      tooltip: 'Compartir en otras redes',
                      visualDensity: VisualDensity.compact,
                      color: ZColors.gris,
                      onPressed: () => compartirFuera(btn, post: post),
                      icon: const Icon(Icons.share_outlined, size: 20),
                    ),
                  ),
                  _BotonGuardar(postId: post.id),
                  const Spacer(),
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_horiz, color: ZColors.gris),
                    tooltip: 'Más opciones',
                    onSelected: (v) async {
                      if (v == 'editar') {
                        await editarTexto(
                          context,
                          titulo: 'Editar publicación',
                          inicial: post.text,
                          maxChars: service.maxCharsPublicar,
                          // Con foto, vídeo, enlace o cita, el texto puede quedar vacío.
                          puedeQuedarVacio: post.imageUrls.isNotEmpty ||
                              post.videoUrl != null ||
                              post.link != null ||
                              post.quote != null,
                          guardar: (t) => service.editPost(post, t),
                        );
                      } else if (v == 'borrar') {
                        await service.deletePost(post.id);
                        if (!openOnTap && context.mounted) Navigator.of(context).pop();
                      } else if (v == 'fijar' || v == 'desfijar') {
                        await service.setPinned(post, v == 'fijar');
                      } else if (v == 'guardar') {
                        await guardarFotos(context, post.imageUrls, post: post);
                      } else if (v == 'guardarVideo') {
                        await guardarVideo(context, post.videoUrl!, post: post);
                      } else if (v == 'copiar') {
                        final m = ScaffoldMessenger.maybeOf(context);
                        await Clipboard.setData(ClipboardData(text: textoParaCompartir(post)));
                        m?.showSnackBar(const SnackBar(content: Text('Texto copiado')));
                      } else if (v == 'denunciar') {
                        await _report(context);
                      } else if (v == 'bloquear' && context.mounted) {
                        await confirmBlock(context, post.authorId, post.authorHandle);
                      }
                    },
                    itemBuilder: (_) => [
                      if (post.imageUrls.isNotEmpty)
                        PopupMenuItem(
                          value: 'guardar',
                          child: Text(post.imageUrls.length == 1 ? 'Guardar foto' : 'Guardar fotos'),
                        ),
                      if (post.videoUrl != null)
                        const PopupMenuItem(value: 'guardarVideo', child: Text('Guardar vídeo')),
                      const PopupMenuItem(value: 'copiar', child: Text('Copiar texto')),
                      if (canPin)
                        PopupMenuItem(
                          value: showPinned ? 'desfijar' : 'fijar',
                          child: Text(showPinned ? 'Desfijar' : 'Fijar arriba para todos'),
                        ),
                      // Un «compartido» sin texto propio no tiene nada que editar.
                      if (mine && !post.isPlainRepost)
                        const PopupMenuItem(value: 'editar', child: Text('Editar')),
                      if (mine) const PopupMenuItem(value: 'borrar', child: Text('Borrar')),
                      if (!mine) const PopupMenuItem(value: 'denunciar', child: Text('Denunciar')),
                      if (!mine)
                        PopupMenuItem(value: 'bloquear', child: Text('Bloquear a @${post.authorHandle}')),
                    ],
                  ),
                ]),
              ],
            ),
          ),
        ],
       ),
      ]),
      ),
    );
  }

  Future<void> _report(BuildContext context) async {
    const reasons = ['Spam', 'Acoso o insultos', 'Discurso de odio', 'Contenido sexual', 'Otro'];
    final reason = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('¿Por qué denuncias esta publicación?',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          ),
          for (final r in reasons) ListTile(title: Text(r), onTap: () => Navigator.pop(ctx, r)),
        ]),
      ),
    );
    if (reason == null) return;
    await ZurdoService.instance.report(post, reason);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Gracias, revisaremos la denuncia')));
    }
  }
}

/// Fotos de una publicación: 1 grande, o una cuadrícula de 2 a 4.
class PostImages extends StatelessWidget {
  const PostImages({super.key, required this.urls, this.post});
  final List<String> urls;

  /// Publicación a la que pertenecen (para guardar o compartir desde el visor).
  final Post? post;

  void _open(BuildContext context, int i) => Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true, builder: (_) => PhotoViewer(urls: urls, initial: i, post: post)));

  Widget _img(BuildContext context, int i) => GestureDetector(
        onTap: () => _open(context, i),
        child: Image.network(
          urls[i],
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          fit: BoxFit.cover,
          cacheWidth: 900,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : Container(color: ZColors.linea),
          errorBuilder: (_, __, ___) => Container(
              color: ZColors.linea, child: Icon(Icons.broken_image_outlined, color: ZColors.gris)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    const gap = 3.0;
    Widget grid;
    if (urls.length == 1) {
      grid = AspectRatio(aspectRatio: 4 / 3, child: _img(context, 0));
    } else {
      final cells = [for (var i = 0; i < urls.length; i++) Expanded(child: _img(context, i))];
      Widget row(List<Widget> c) => Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < c.length; i++) ...[if (i > 0) const SizedBox(width: gap), c[i]],
          ]));
      grid = AspectRatio(
        aspectRatio: 16 / 10,
        child: urls.length == 2
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [cells[0], const SizedBox(width: gap), cells[1]])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                row([cells[0], cells[1]]),
                const SizedBox(height: gap),
                row(cells.sublist(2)),
              ]),
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(14), child: grid);
  }
}

/// Visor a pantalla completa con zoom. Si se conoce la publicación, permite guardar y compartir la foto.
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({super.key, required this.urls, this.initial = 0, this.post});
  final List<String> urls;
  final int initial;
  final Post? post;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final _controller = PageController(initialPage: widget.initial);
  late int _actual = widget.initial;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: widget.urls.length > 1
            ? Text('${_actual + 1} / ${widget.urls.length}', style: const TextStyle(fontSize: 16))
            : null,
        actions: post == null
            ? null
            : [
                IconButton(
                  tooltip: 'Guardar foto',
                  icon: const Icon(Icons.download),
                  onPressed: () => guardarFotos(context, widget.urls, post: post, solo: _actual),
                ),
                Builder(
                  builder: (btn) => IconButton(
                    tooltip: 'Compartir en otras redes',
                    icon: const Icon(Icons.share),
                    onPressed: () => compartirFuera(btn, post: post, soloFoto: _actual),
                  ),
                ),
              ],
      ),
      body: SafeArea(top: false, child: PageView.builder(
        controller: _controller,
        itemCount: widget.urls.length,
        onPageChanged: (i) => setState(() => _actual = i),
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 4,
          child: Center(
              child: Image.network(widget.urls[i],
                  fit: BoxFit.contain, webHtmlElementStrategy: WebHtmlElementStrategy.fallback)),
        ),
      )),
    );
  }
}

/// Pide una cita opcional y comparte la publicación (o el comentario) como un retweet.
Future<void> compartir(BuildContext context, {required Post post, Comment? comment}) async {
  final original = comment == null && post.isPlainRepost ? post.quote! : null;
  final quien = comment?.authorHandle ?? original?.authorHandle ?? post.authorHandle;
  final texto = comment?.text ?? original?.text ?? post.text;
  final controller = TextEditingController();
  final cita = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(comment == null ? 'Compartir publicación' : 'Compartir comentario'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: controller,
          autofocus: true,
          maxLength: ZurdoService.maxChars,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Añade un comentario (opcional)'),
        ),
        Text('@$quien: $texto',
            maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: ZColors.gris)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton.icon(
          onPressed: () => Navigator.pop(ctx, controller.text),
          style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
          icon: const Icon(Icons.repeat, size: 18),
          label: const Text('Compartir'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (cita == null) return;
  try {
    await ZurdoService.instance.repost(post: post, comment: comment, text: cita);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Compartido en tu perfil')));
    }
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Recuadro con la publicación o el comentario compartido. Al tocarlo, abre el original.
class QuoteCard extends StatelessWidget {
  const QuoteCard({super.key, required this.quote});
  final Quote quote;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => PostScreen(postId: quote.postId))),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          border: Border.all(color: ZColors.linea),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(
              child: Text(quote.authorName,
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text('@${quote.authorHandle}',
                  overflow: TextOverflow.ellipsis, style: TextStyle(color: ZColors.gris)),
            ),
          ]),
          if (quote.isComment)
            Text('Comentario', style: TextStyle(color: ZColors.gris, fontSize: 12)),
          if (quote.text.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(quote.text, maxLines: 6, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, height: 1.35)),
          ],
          if (quote.imageUrl != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                quote.imageUrl!,
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                height: 140,
                width: double.infinity,
                fit: BoxFit.cover,
                cacheWidth: 700,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Marcador: guarda la publicación en «Guardados» (privado) o la quita.
class _BotonGuardar extends StatelessWidget {
  const _BotonGuardar({required this.postId});
  final String postId;

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    return ValueListenableBuilder<Set<String>>(
      valueListenable: service.guardados,
      builder: (context, guardados, _) {
        final guardado = guardados.contains(postId);
        return IconButton(
          tooltip: guardado ? 'Quitar de Guardados' : 'Guardar',
          visualDensity: VisualDensity.compact,
          color: guardado ? ZColors.morado : ZColors.gris,
          onPressed: () async {
            final m = ScaffoldMessenger.maybeOf(context);
            try {
              final ahora = await service.alternarGuardado(postId);
              m
                ?..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(
                  duration: const Duration(seconds: 2),
                  content: Text(ahora ? 'Guardado en Guardados' : 'Quitado de Guardados'),
                ));
            } catch (_) {
              m?.showSnackBar(const SnackBar(content: Text('No se pudo guardar. Inténtalo de nuevo')));
            }
          },
          icon: Icon(guardado ? Icons.bookmark : Icons.bookmark_border, size: 21),
        );
      },
    );
  }
}

/// Texto de una publicación en el feed: si es largo, sale recortado con «Mostrar más».
class _TextoRecortable extends StatefulWidget {
  const _TextoRecortable({required this.texto});
  final String texto;

  static const _maxCaracteres = 320;
  static const _maxLineas = 8;

  @override
  State<_TextoRecortable> createState() => _TextoRecortableState();
}

class _TextoRecortableState extends State<_TextoRecortable> {
  bool _entero = false;

  /// Corta por caracteres o por líneas, en el último espacio, sin partir palabras.
  String? get _recorte {
    final t = widget.texto;
    var corte = t.length > _TextoRecortable._maxCaracteres ? _TextoRecortable._maxCaracteres : t.length;
    var lineas = 0;
    for (var i = 0; i < corte; i++) {
      if (t.codeUnitAt(i) == 10 && ++lineas >= _TextoRecortable._maxLineas) {
        corte = i;
        break;
      }
    }
    if (corte >= t.length) return null;
    final espacio = t.lastIndexOf(RegExp(r'\s'), corte);
    if (espacio > corte * 0.6) corte = espacio;
    return '${t.substring(0, corte).trimRight()}…';
  }

  @override
  Widget build(BuildContext context) {
    const estilo = TextStyle(fontSize: 15, height: 1.35);
    final recorte = _entero ? null : _recorte;
    if (recorte == null) return Text(widget.texto, style: estilo);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(recorte, style: estilo),
      InkWell(
        onTap: () => setState(() => _entero = true),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text('Mostrar más',
              style: TextStyle(fontSize: 15, color: ZColors.morado, fontWeight: FontWeight.w600)),
        ),
      ),
    ]);
  }
}
