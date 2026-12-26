import 'package:flutter/material.dart';

import '../screens/profile_screen.dart';
import '../services/zurdo_service.dart';
import 'insignias.dart';
import 'post_tile.dart';

/// Fila de una persona: foto, nombre, @usuario y botón de seguir.
/// [user] son los datos de su perfil más su identificador en 'id'.
class PersonTile extends StatelessWidget {
  const PersonTile({super.key, required this.user, this.marcarTeSigue = false});
  final Map<String, dynamic> user;

  /// Muestra la etiqueta «Te sigue» si esa persona sigue a quien tiene la sesión abierta.
  final bool marcarTeSigue;

  @override
  Widget build(BuildContext context) {
    final id = user['id'] as String;
    final name = user['name'] as String? ?? '';
    final handle = user['handle'] as String? ?? '';
    final bio = user['bio'] as String? ?? '';
    final badge = badgeFor(user);
    return ListTile(
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => ProfileScreen(userId: id, showBack: true))),
      leading: Avatar(name: name, handle: handle, photoUrl: user['photoUrl'] as String?),
      title: Row(children: [
        Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
        if (badge != null) ...[const SizedBox(width: 4), badge],
        InsigniaDePerfil(user: user),
        if (marcarTeSigue && id != ZurdoService.instance.uid) ...[
          const SizedBox(width: 8),
          _TeSigue(userId: id),
        ],
      ]),
      subtitle: Text(bio.isEmpty ? '@$handle' : '@$handle · $bio',
          maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: id == ZurdoService.instance.uid ? null : FollowButton(key: ValueKey(id), userId: id),
    );
  }
}

class FollowButton extends StatefulWidget {
  const FollowButton({super.key, required this.userId});
  final String userId;

  @override
  State<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends State<FollowButton> {
  late final _following = ZurdoService.instance.isFollowing(widget.userId);

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
        stream: _following,
        builder: (context, s) {
          final following = s.data ?? false;
          void toggle() => ZurdoService.instance.toggleFollow(widget.userId);
          return following
              ? OutlinedButton(onPressed: toggle, child: const Text('Siguiendo'))
              : FilledButton(
                  // El tema hace los botones a todo lo ancho; dentro de una fila no cabe.
                  style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
                  onPressed: toggle,
                  child: const Text('Seguir'));
        },
      );
}

/// Etiqueta «Te sigue»: solo aparece si esa persona sigue a quien mira la lista.
class _TeSigue extends StatefulWidget {
  const _TeSigue({required this.userId});
  final String userId;

  @override
  State<_TeSigue> createState() => _TeSigueState();
}

class _TeSigueState extends State<_TeSigue> {
  late final _followsMe = ZurdoService.instance.followsMe(widget.userId);

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
        stream: _followsMe,
        builder: (context, s) {
          if (s.data != true) return const SizedBox.shrink();
          final color = Theme.of(context).colorScheme.onSurfaceVariant;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text('Te sigue', style: TextStyle(fontSize: 11, color: color)),
          );
        },
      );
}
