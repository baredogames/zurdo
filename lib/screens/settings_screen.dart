import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/post_tile.dart';
import 'login_screen.dart' show abrirWeb, kNormasUrl, kPrivacidadUrl;

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    return Scaffold(
      appBar: AppBar(title: Text('Ajustes', style: zTitle(22))),
      body: ListView(children: [
        ListTile(
          leading: const Icon(Icons.block),
          title: const Text('Usuarios bloqueados'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const BlockedUsersScreen())),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.gavel_outlined),
          title: const Text('Normas de uso'),
          trailing: const Icon(Icons.open_in_new, size: 20),
          onTap: () => abrirWeb(kNormasUrl),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: const Text('Política de privacidad'),
          trailing: const Icon(Icons.open_in_new, size: 20),
          onTap: () => abrirWeb(kPrivacidadUrl),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Cerrar sesión'),
          onTap: () async {
            Navigator.of(context).popUntil((r) => r.isFirst);
            await service.signOut();
          },
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.delete_forever, color: ZColors.rojo),
          title: const Text('Eliminar mi cuenta', style: TextStyle(color: ZColors.rojo)),
          subtitle: const Text('Borra tu perfil y todas tus publicaciones'),
          onTap: () => _confirmDelete(context),
        ),
      ]),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar tu cuenta?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Se borrarán tu perfil, tus publicaciones y tus seguidores. '
              'No se puede deshacer.'),
          const SizedBox(height: 16),
          TextField(
            controller: pass,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Escribe tu contraseña para confirmar'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar', style: TextStyle(color: ZColors.rojo)),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await ZurdoService.instance.deleteAccount(pass.text);
      navigator.popUntil((r) => r.isFirst);
    } on FirebaseAuthException catch (e) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(
          content: Text(e.code == 'invalid-credential' || e.code == 'wrong-password'
              ? 'Contraseña incorrecta'
              : 'No se pudo eliminar: ${e.code}')));
    } catch (e) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('No se pudo eliminar: $e')));
    }
  }
}

class BlockedUsersScreen extends StatelessWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    return Scaffold(
      appBar: AppBar(title: Text('Bloqueados', style: zTitle(22))),
      body: ValueListenableBuilder<Set<String>>(
        valueListenable: service.blocked,
        builder: (context, blocked, _) {
          if (blocked.isEmpty) {
            return const Center(
                child: Text('No has bloqueado a nadie', style: TextStyle(color: ZColors.gris)));
          }
          final ids = blocked.toList();
          return ListView.separated(
            itemCount: ids.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) => StreamBuilder<Map<String, dynamic>?>(
              stream: service.user(ids[i]),
              builder: (context, snap) {
                final u = snap.data;
                final name = u?['name'] as String? ?? 'Usuario eliminado';
                final handle = u?['handle'] as String? ?? '';
                return ListTile(
                  leading: Avatar(name: name, handle: handle, radius: 20),
                  title: Text(name),
                  subtitle: handle.isEmpty ? null : Text('@$handle'),
                  trailing: OutlinedButton(
                    onPressed: () => service.unblock(ids[i]),
                    child: const Text('Desbloquear'),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
