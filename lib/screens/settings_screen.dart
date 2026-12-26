import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/post_tile.dart';
import '../widgets/acepto_normas.dart' show abrirWeb, kNormasUrl, kPrivacidadUrl;
import 'profile_screen.dart' show formatearNumero;
import 'guardados_screen.dart';
import 'verification_requests_screen.dart';
import 'verification_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    return Scaffold(
      appBar: AppBar(title: Text('Ajustes', style: zTitle(22))),
      body: ListView(children: [
        // Cuentas antiguas con el correo sin verificar: siguen funcionando, pero se lo sugerimos.
        if (service.suggestVerification) ...[
          ListTile(
            leading: Icon(Icons.mark_email_unread_outlined, color: ZColors.morado),
            title: const Text('Verificar mi correo'),
            subtitle: const Text('Te enviamos un enlace. Así podrás recuperar la cuenta si olvidas la contraseña.'),
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await service.sendVerificationEmail();
                messenger.showSnackBar(const SnackBar(
                    content: Text('Correo enviado. Pulsa el enlace y vuelve a abrir Zurdo.')));
              } on FirebaseAuthException catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('No se pudo enviar: ${e.code}')));
              }
            },
          ),
          const Divider(height: 1),
        ],
        ListTile(
          leading: const VerifiedBadge(size: 24),
          title: const Text('Verificar mi cuenta'),
          subtitle: const Text('Gratis. Insignia de cuenta auténtica'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const VerificationScreen())),
        ),
        const Divider(height: 1),
        // Solo las cuentas oficiales revisan las solicitudes.
        ValueListenableBuilder<List<String>>(
          valueListenable: service.officialIds,
          builder: (context, official, _) => !official.contains(service.uid)
              ? const SizedBox.shrink()
              : Column(children: [
                  ListTile(
                    leading: const OfficialBadge(size: 24),
                    title: const Text('Solicitudes de verificación'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const VerificationRequestsScreen())),
                  ),
                  const Divider(height: 1),
                ]),
        ),
        ListTile(
          leading: const Icon(Icons.bookmark_border),
          title: const Text('Guardados'),
          subtitle: const Text('Las publicaciones que guardas. Solo tú las ves'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const GuardadosScreen())),
        ),
        const Divider(height: 1),
        ValueListenableBuilder<bool>(
          valueListenable: service.ocultoInsignias,
          builder: (context, oculto, _) => SwitchListTile(
            secondary: const Icon(Icons.military_tech_outlined),
            title: const Text('Mostrar mis insignias'),
            subtitle: const Text('Junto a tu nombre y en tu perfil. No cambia la verificación'),
            value: !oculto,
            onChanged: (mostrar) async {
              final m = ScaffoldMessenger.of(context);
              try {
                await service.ocultarInsignias(!mostrar);
              } catch (_) {
                m.showSnackBar(const SnackBar(content: Text('No se pudo guardar. Inténtalo de nuevo')));
              }
            },
          ),
        ),
        const Divider(height: 1),
        // Claro / Oscuro / Sistema. Se guarda en este dispositivo.
        ValueListenableBuilder<ThemeMode>(
          valueListenable: temaElegido,
          builder: (context, modo, _) => ListTile(
            leading: Icon(modo == ThemeMode.dark
                ? Icons.dark_mode_outlined
                : modo == ThemeMode.light
                    ? Icons.light_mode_outlined
                    : Icons.brightness_auto_outlined),
            title: const Text('Tema'),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.light, label: Text('Claro')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Oscuro')),
                  ButtonSegment(value: ThemeMode.system, label: Text('Sistema')),
                ],
                selected: {modo},
                onSelectionChanged: (s) => guardarTema(s.first),
              ),
            ),
          ),
        ),
        const Divider(height: 1),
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
        // Acerca de Zurdo: cuántas personas hay registradas (consulta de conteo).
        FutureBuilder<int>(
          future: service.totalUsers(),
          builder: (context, snap) => ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Acerca de Zurdo'),
            subtitle: Text(switch (snap.data) {
              null => 'Contando personas…',
              0 => 'No se pudo contar ahora mismo',
              1 => '1 persona registrada',
              final n => '${formatearNumero(n)} personas registradas',
            }),
          ),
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
    final conContrasena = ZurdoService.instance.usesPassword;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar tu cuenta?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Se borrarán tu perfil, tus publicaciones y tus seguidores. '
              'No se puede deshacer.'),
          const SizedBox(height: 16),
          if (conContrasena)
            TextField(
              controller: pass,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Escribe tu contraseña para confirmar'),
            )
          else
            Text('Para confirmar, te pediremos que vuelvas a entrar con tu cuenta.',
                style: TextStyle(color: ZColors.gris)),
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
      await ZurdoService.instance.deleteAccount(password: pass.text);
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
            return Center(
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
