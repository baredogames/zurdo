import 'package:flutter/material.dart';

import '../models/notification.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/post_tile.dart';
import 'post_screen.dart';
import 'profile_screen.dart';
import 'verification_screen.dart';

/// Avisos: quién comentó tus publicaciones y quién empezó a seguirte.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.visible});

  /// Cuando la pestaña está a la vista, los avisos se marcan como leídos.
  final bool visible;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _service = ZurdoService.instance;
  late final _stream = _service.notifications();

  @override
  void didUpdateWidget(covariant NotificationsScreen old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) _service.markAllRead();
  }

  void _open(AppNotification n) {
    final page = n.type == 'verificacion'
        ? const VerificationScreen()
        : (n.type == 'comment' || n.type == 'reply' || n.type == 'repost') && n.postId != null
        ? PostScreen(postId: n.postId!)
        : ProfileScreen(userId: n.fromId, showBack: true);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Avisos', style: zTitle(22)),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
      ),
      body: ValueListenableBuilder<Set<String>>(
        valueListenable: _service.blocked,
        builder: (context, blocked, _) => StreamBuilder<List<AppNotification>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(
                  child: Padding(padding: const EdgeInsets.all(24), child: Text('Error: ${snap.error}')));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!.where((n) => !blocked.contains(n.fromId)).toList();
            if (list.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Aquí verás quién comenta tus publicaciones, quién responde a tus comentarios y quién empieza a seguirte.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ZColors.gris),
                  ),
                ),
              );
            }
            return ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final n = list[i];
                final isReply = n.type == 'reply';
                final isRepost = n.type == 'repost';
                final isComment = n.type == 'comment' || isReply;
                if (n.type == 'verificacion') {
                  return ListTile(
                    tileColor: n.read ? null : ZColors.crema.withValues(alpha: 0.7),
                    onTap: () => _open(n),
                    leading: const CircleAvatar(
                      backgroundColor: ZColors.crema,
                      child: VerifiedBadge(size: 26),
                    ),
                    title: Text(n.text ?? 'Verificación de tu cuenta'),
                    subtitle: Text('@${n.fromHandle} · ${timeAgo(n.createdAt)}'),
                  );
                }
                return ListTile(
                  tileColor: n.read ? null : ZColors.crema.withValues(alpha: 0.7),
                  onTap: () => _open(n),
                  leading: Stack(clipBehavior: Clip.none, children: [
                    UserAvatar(userId: n.fromId, name: n.fromName, handle: n.fromHandle),
                    Positioned(
                      right: -4,
                      bottom: -4,
                      child: CircleAvatar(
                        radius: 11,
                        backgroundColor: isComment || isRepost ? ZColors.morado : ZColors.rojo,
                        child: Icon(
                            isRepost
                                ? Icons.repeat
                                : isReply
                                    ? Icons.reply
                                    : isComment
                                        ? Icons.chat_bubble
                                        : Icons.person_add,
                            size: 12, color: Colors.white),
                      ),
                    ),
                  ]),
                  title: Text.rich(TextSpan(children: [
                    TextSpan(text: n.fromName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    TextSpan(
                        text: isRepost
                            ? ' compartió lo que escribiste'
                            : isReply
                            ? ' respondió a tu comentario'
                            : isComment
                                ? ' comentó tu publicación'
                                : ' empezó a seguirte'),
                  ])),
                  subtitle: Text(
                    (isComment || isRepost) && (n.text ?? '').isNotEmpty
                        ? '«${n.text}» · ${timeAgo(n.createdAt)}'
                        : '@${n.fromHandle} · ${timeAgo(n.createdAt)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
