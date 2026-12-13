import 'package:flutter/material.dart';

import '../models/chat.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/post_tile.dart';
import 'chat_screen.dart';

/// Lista de conversaciones privadas.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key});

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final _service = ZurdoService.instance;
  late final _chats = _service.chats();

  void _nuevo() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const NewChatScreen()));

  @override
  Widget build(BuildContext context) {
    final me = _service.uid;
    return Scaffold(
      appBar: AppBar(
        title: Text('Mensajes', style: zTitle(22)),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: ZColors.rojo,
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
        tooltip: 'Nuevo mensaje',
        onPressed: _nuevo,
        child: const Icon(Icons.edit_outlined),
      ),
      body: ValueListenableBuilder<Set<String>>(
        valueListenable: _service.blocked,
        builder: (context, blocked, _) => StreamBuilder<List<Chat>>(
          stream: _chats,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(
                  child: Padding(padding: const EdgeInsets.all(24), child: Text('Error: ${snap.error}')));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!.where((c) => !blocked.contains(c.otherId(me))).toList();
            if (list.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text(
                      'Aquí verás tus mensajes privados.\nPuedes escribir a quien sigues y te sigue.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: ZColors.gris),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size(160, 44)),
                      onPressed: _nuevo,
                      child: const Text('Escribir un mensaje'),
                    ),
                  ]),
                ),
              );
            }
            return ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) => _ChatTile(chat: list[i], key: ValueKey(list[i].id)),
            );
          },
        ),
      ),
    );
  }
}

class _ChatTile extends StatefulWidget {
  const _ChatTile({super.key, required this.chat});
  final Chat chat;

  @override
  State<_ChatTile> createState() => _ChatTileState();
}

class _ChatTileState extends State<_ChatTile> {
  final _service = ZurdoService.instance;
  late final _otherId = widget.chat.otherId(_service.uid);
  late final _user = _service.user(_otherId);

  @override
  Widget build(BuildContext context) {
    final c = widget.chat;
    final me = _service.uid;
    final unread = c.unreadFor(me);
    return StreamBuilder<Map<String, dynamic>?>(
      stream: _user,
      builder: (context, snap) {
        final u = snap.data;
        final name = u?['name'] as String? ?? '';
        final handle = u?['handle'] as String? ?? '';
        final texto = c.lastFrom == me ? 'Tú: ${c.lastText}' : c.lastText;
        return ListTile(
          tileColor: unread ? ZColors.crema.withValues(alpha: 0.7) : null,
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => ChatScreen(otherId: _otherId))),
          leading: Avatar(name: name, handle: handle, photoUrl: u?['photoUrl'] as String?),
          title: Row(children: [
            Flexible(
              child: Text(name.isEmpty ? 'Usuario' : name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.w600)),
            ),
            if (handle.isNotEmpty)
              Flexible(
                child: Text(' @$handle',
                    overflow: TextOverflow.ellipsis, style: const TextStyle(color: ZColors.gris)),
              ),
          ]),
          subtitle: Text(
            '$texto · ${timeAgo(c.lastAt)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: unread ? ZColors.tinta : ZColors.gris,
              fontWeight: unread ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
          trailing: unread ? const CircleAvatar(radius: 5, backgroundColor: ZColors.rojo) : null,
        );
      },
    );
  }
}

/// Elegir a quién escribir: solo personas que sigo y me siguen.
class NewChatScreen extends StatefulWidget {
  const NewChatScreen({super.key});

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _service = ZurdoService.instance;
  late final _mutual = _service.mutualIds();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Nuevo mensaje', style: zTitle(22)),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
      ),
      body: ValueListenableBuilder<Set<String>>(
        valueListenable: _service.blocked,
        builder: (context, blocked, _) => StreamBuilder<List<String>>(
          stream: _mutual,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(
                  child: Padding(padding: const EdgeInsets.all(24), child: Text('Error: ${snap.error}')));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final ids = snap.data!.where((id) => !blocked.contains(id)).toList();
            if (ids.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Todavía no tienes a nadie a quien escribir.\n'
                    'Los mensajes privados son entre personas que se siguen mutuamente.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ZColors.gris),
                  ),
                ),
              );
            }
            return ListView.separated(
              itemCount: ids.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) => _PersonTile(userId: ids[i], key: ValueKey(ids[i])),
            );
          },
        ),
      ),
    );
  }
}

class _PersonTile extends StatefulWidget {
  const _PersonTile({super.key, required this.userId});
  final String userId;

  @override
  State<_PersonTile> createState() => _PersonTileState();
}

class _PersonTileState extends State<_PersonTile> {
  late final _user = ZurdoService.instance.user(widget.userId);

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: _user,
        builder: (context, snap) {
          final u = snap.data;
          final name = u?['name'] as String? ?? '';
          final handle = u?['handle'] as String? ?? '';
          return ListTile(
            leading: Avatar(name: name, handle: handle, photoUrl: u?['photoUrl'] as String?),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('@$handle'),
            onTap: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => ChatScreen(otherId: widget.userId))),
          );
        },
      );
}
