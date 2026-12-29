import 'package:flutter/material.dart';

import '../models/comment.dart';
import '../models/post.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/editar_texto.dart';
import '../widgets/insignias.dart';
import '../widgets/post_tile.dart';
import 'profile_screen.dart';

/// Una publicación con sus comentarios y la caja para comentar.
class PostScreen extends StatefulWidget {
  const PostScreen({super.key, required this.postId, this.writeComment = false});
  final String postId;
  final bool writeComment;

  @override
  State<PostScreen> createState() => _PostScreenState();
}

class _PostScreenState extends State<PostScreen> {
  final _service = ZurdoService.instance;
  late final _post = _service.post(widget.postId);
  late final _comments = _service.comments(widget.postId);
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _enviando = false;

  /// Comentario al que se está respondiendo (null = responder a la publicación).
  Comment? _replyTo;

  void _responder(Comment c) {
    setState(() => _replyTo = c);
    _focus.requestFocus();
  }

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    if (widget.writeComment) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _enviar(Post post) async {
    setState(() => _enviando = true);
    try {
      await _service.addComment(post, _text.text, replyTo: _replyTo);
      _text.clear();
      _focus.unfocus();
      if (mounted) setState(() => _replyTo = null);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Ordena los comentarios como un hilo: cada respuesta justo debajo del
  /// comentario al que responde. Devuelve cada comentario con su nivel (0 = raíz).
  /// Si el comentario respondido se borró, la respuesta pasa a ser raíz.
  static List<(Comment, int)> _enHilo(List<Comment> comments) {
    final ids = {for (final c in comments) c.id};
    final hijos = <String, List<Comment>>{};
    final raices = <Comment>[];
    for (final c in comments) {
      final p = c.parentId;
      if (p != null && p != c.id && ids.contains(p)) {
        (hijos[p] ??= []).add(c);
      } else {
        raices.add(c);
      }
    }
    final out = <(Comment, int)>[];
    final vistos = <String>{};
    void add(Comment c, int depth) {
      if (!vistos.add(c.id)) return;
      out.add((c, depth));
      for (final h in hijos[c.id] ?? const <Comment>[]) {
        add(h, depth + 1);
      }
    }

    for (final r in raices) {
      add(r, 0);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Publicación', style: zTitle(20)),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
      ),
      body: StreamBuilder<Post?>(
        stream: _post,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final post = snap.data;
          if (post == null) {
            return Center(
                child: Text('Esta publicación se ha borrado', style: TextStyle(color: ZColors.gris)));
          }
          final len = _text.text.trim().length;
          final canSend = len > 0 && len <= ZurdoService.maxChars && !_enviando;
          return Column(children: [
            Expanded(
              child: ValueListenableBuilder<Set<String>>(
                valueListenable: _service.blocked,
                builder: (context, blocked, _) => StreamBuilder<List<Comment>>(
                  stream: _comments,
                  builder: (context, cs) {
                    final comments = _enHilo((cs.data ?? const <Comment>[])
                        .where((c) => !blocked.contains(c.authorId))
                        .toList());
                    return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
                      PostTile(
                        post: post,
                        openOnTap: false,
                        onComment: () {
                          setState(() => _replyTo = null);
                          _focus.requestFocus();
                        },
                      ),
                      const Divider(height: 1),
                      if (cs.hasError)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text('Error al cargar los comentarios: ${cs.error}'),
                        )
                      else if (!cs.hasData)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (comments.isEmpty)
                        Padding(
                          padding: EdgeInsets.all(32),
                          child: Text('Aún no hay comentarios. ¡Sé la primera persona en comentar!',
                              textAlign: TextAlign.center, style: TextStyle(color: ZColors.gris)),
                        )
                      else
                        for (final (c, depth) in comments) ...[
                          _CommentTile(
                            comment: c,
                            post: post,
                            depth: depth,
                            onReply: () => _responder(c),
                          ),
                          Divider(height: 1, indent: 60 + _indent(depth)),
                        ],
                    ]);
                  },
                ),
              ),
            ),
            const Divider(height: 1),
            if (_replyTo != null)
              Container(
                color: ZColors.crema.withValues(alpha: 0.7),
                padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
                child: Row(children: [
                  Icon(Icons.reply, size: 18, color: ZColors.gris),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('Respondiendo a @${_replyTo!.authorHandle}',
                        overflow: TextOverflow.ellipsis, style: TextStyle(color: ZColors.gris)),
                  ),
                  IconButton(
                    tooltip: 'Cancelar respuesta',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(() => _replyTo = null),
                  ),
                ]),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: ZurdoService.maxChars,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Responde a @${_replyTo?.authorHandle ?? post.authorHandle}',
                        counterText: '',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: ZColors.rojo),
                    tooltip: 'Enviar comentario',
                    onPressed: canSend ? () => _enviar(post) : null,
                    icon: _enviando
                        ? const SizedBox(
                            width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.send, color: Colors.white),
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// Sangría de una respuesta según su nivel. A partir del 4.º nivel ya no se
/// mete más a la derecha, para que se lea bien en el móvil.
double _indent(int depth) => (depth > 4 ? 4 : depth) * 24.0;

/// Estilo de los botones pequeños de cada comentario.
final _accion = TextButton.styleFrom(
  foregroundColor: ZColors.gris,
  padding: EdgeInsets.zero,
  minimumSize: const Size(0, 32),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment, required this.post, required this.depth, required this.onReply});
  final Comment comment;
  final Post post;
  final int depth;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    final mine = comment.authorId == service.uid;
    final canDelete = mine || post.authorId == service.uid;
    void openProfile() => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ProfileScreen(userId: comment.authorId, showBack: true)));
    return Padding(
      padding: EdgeInsets.fromLTRB(16 + _indent(depth), 10, 4, 2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: openProfile,
          child: UserAvatar(
              userId: comment.authorId,
              name: comment.authorName,
              handle: comment.authorHandle,
              radius: depth == 0 ? 18 : 14),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                child: Text(comment.authorName,
                    overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              InsigniasDeUsuario(userId: comment.authorId),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                    '@${comment.authorHandle} · ${timeAgo(comment.createdAt)}${comment.editado ? ' · Editado' : ''}',
                    overflow: TextOverflow.ellipsis, style: TextStyle(color: ZColors.gris, fontSize: 13)),
              ),
            ]),
            if (comment.replyToHandle != null)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text('En respuesta a @${comment.replyToHandle}',
                    style: TextStyle(color: ZColors.gris, fontSize: 12)),
              ),
            const SizedBox(height: 2),
            Text(comment.text, style: const TextStyle(fontSize: 15, height: 1.35)),
            Row(children: [
              TextButton.icon(
                onPressed: onReply,
                style: _accion,
                icon: const Icon(Icons.reply, size: 16),
                label: const Text('Responder', style: TextStyle(fontSize: 13)),
              ),
              const SizedBox(width: 14),
              StreamBuilder<bool>(
                stream: service.isCommentLiked(post.id, comment.id),
                builder: (context, snap) {
                  final liked = snap.data ?? false;
                  return TextButton.icon(
                    onPressed: () => service.toggleCommentLike(post.id, comment.id),
                    style: _accion.copyWith(
                        foregroundColor: WidgetStatePropertyAll(liked ? ZColors.rojo : ZColors.gris)),
                    icon: Icon(liked ? Icons.favorite : Icons.favorite_border, size: 16),
                    label: Text('${comment.likeCount}', style: const TextStyle(fontSize: 13)),
                  );
                },
              ),
              const SizedBox(width: 14),
              TextButton.icon(
                onPressed: () => compartir(context, post: post, comment: comment),
                style: _accion,
                icon: const Icon(Icons.repeat, size: 16),
                label: const Text('Compartir', style: TextStyle(fontSize: 13)),
              ),
            ]),
          ]),
        ),
        PopupMenuButton<String>(
          icon: Icon(Icons.more_horiz, color: ZColors.gris, size: 20),
          tooltip: 'Más opciones',
          onSelected: (v) async {
            if (v == 'editar') {
              await editarTexto(
                context,
                titulo: comment.parentId == null ? 'Editar comentario' : 'Editar respuesta',
                inicial: comment.text,
                maxChars: ZurdoService.maxChars,
                guardar: (t) => service.editComment(post.id, comment, t),
              );
            } else if (v == 'borrar') {
              await service.deleteComment(post.id, comment.id);
            } else if (v == 'bloquear' && context.mounted) {
              await confirmBlock(context, comment.authorId, comment.authorHandle);
            }
          },
          itemBuilder: (_) => [
            if (mine) const PopupMenuItem(value: 'editar', child: Text('Editar')),
            if (canDelete) const PopupMenuItem(value: 'borrar', child: Text('Borrar comentario')),
            if (!mine) PopupMenuItem(value: 'bloquear', child: Text('Bloquear a @${comment.authorHandle}')),
          ],
        ),
      ]),
    );
  }
}
