import 'package:flutter/material.dart';

import '../models/post.dart';
import '../screens/profile_screen.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';

const _avatarColors = [ZColors.rojo, ZColors.morado, Color(0xFFB8860B), Color(0xFF2F6B5E)];

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.handle, this.radius = 22});
  final String name;
  final String handle;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final color = _avatarColors[handle.hashCode.abs() % _avatarColors.length];
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: Text(initial,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: radius * 0.8)),
    );
  }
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

/// Lista de publicaciones a partir de un stream.
class PostList extends StatelessWidget {
  const PostList({super.key, required this.stream, required this.emptyText});
  final Stream<List<Post>> stream;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Post>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Error al cargar: ${snap.error}', textAlign: TextAlign.center)));
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        return ValueListenableBuilder<Set<String>>(
          valueListenable: ZurdoService.instance.blocked,
          builder: (context, blocked, _) {
            final posts = snap.data!.where((p) => !blocked.contains(p.authorId)).toList();
            if (posts.isEmpty) {
              return Center(
                  child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(emptyText,
                          textAlign: TextAlign.center, style: const TextStyle(color: ZColors.gris))));
            }
            return ListView.separated(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: posts.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) => PostTile(post: posts[i]),
            );
          },
        );
      },
    );
  }
}

class PostTile extends StatelessWidget {
  const PostTile({super.key, required this.post});
  final Post post;

  void _openProfile(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProfileScreen(userId: post.authorId, showBack: true)));

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    final mine = post.authorId == service.uid;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _openProfile(context),
            child: Avatar(name: post.authorName, handle: post.authorHandle),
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
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text('@${post.authorHandle} · ${timeAgo(post.createdAt)}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: ZColors.gris)),
                  ),
                ]),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(post.text, style: const TextStyle(fontSize: 15, height: 1.35)),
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
                  const Spacer(),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz, color: ZColors.gris),
                    tooltip: 'Más opciones',
                    onSelected: (v) async {
                      if (v == 'borrar') {
                        await service.deletePost(post.id);
                      } else if (v == 'denunciar') {
                        await _report(context);
                      } else if (v == 'bloquear' && context.mounted) {
                        await confirmBlock(context, post.authorId, post.authorHandle);
                      }
                    },
                    itemBuilder: (_) => [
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
