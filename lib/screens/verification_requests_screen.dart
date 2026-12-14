import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/acepto_normas.dart' show abrirWeb;
import '../widgets/post_tile.dart';
import 'profile_screen.dart';

/// Solicitudes de verificación pendientes. Solo la ven las cuentas oficiales.
class VerificationRequestsScreen extends StatelessWidget {
  const VerificationRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    return Scaffold(
      appBar: AppBar(title: Text('Solicitudes de verificación', style: zTitle(20))),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: service.pendingVerificationRequests(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
                child: Padding(padding: const EdgeInsets.all(24), child: Text('Error: ${snap.error}')));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          if (list.isEmpty) {
            return const Center(
                child: Text('No hay solicitudes pendientes', style: TextStyle(color: ZColors.gris)));
          }
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) => _Solicitud(req: list[i]),
          );
        },
      ),
    );
  }
}

class _Solicitud extends StatefulWidget {
  const _Solicitud({required this.req});
  final Map<String, dynamic> req;

  @override
  State<_Solicitud> createState() => _SolicitudState();
}

class _SolicitudState extends State<_Solicitud> {
  bool _busy = false;

  Future<void> _review(bool approve) async {
    final req = widget.req;
    var note = '';
    if (!approve) {
      final ctrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('¿Rechazar a @${req['handle']}?'),
          content: TextField(
            controller: ctrl,
            maxLength: 200,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Motivo (lo verá la persona)',
              hintText: 'No encontramos el código en la bio de tu otra red',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Rechazar')),
          ],
        ),
      );
      if (ok != true) return;
      note = ctrl.text;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ZurdoService.instance
          .reviewVerification(req['id'] as String, approve: approve, note: note);
      messenger.showSnackBar(SnackBar(
          content: Text(approve ? '@${req['handle']} verificado' : 'Solicitud rechazada')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final req = widget.req;
    final id = req['id'] as String;
    final name = req['name'] as String? ?? '';
    final handle = req['handle'] as String? ?? '';
    final links = (req['links'] as List?)?.whereType<String>().toList() ?? const [];
    final fecha = (req['createdAt'] as Timestamp?)?.toDate();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: UserAvatar(userId: id, name: name, handle: handle),
          title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text('@$handle${fecha == null ? '' : ' · ${timeAgo(fecha)}'}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => ProfileScreen(userId: id, showBack: true))),
        ),
        Text(req['reason'] as String? ?? '', style: const TextStyle(height: 1.35)),
        const SizedBox(height: 8),
        Text('Código que debe aparecer en su bio: ${req['code']}',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        for (final l in links)
          TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
            onPressed: () => abrirWeb(l),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text(l, overflow: TextOverflow.ellipsis),
          ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(
            onPressed: _busy ? null : () => _review(false),
            child: const Text('Rechazar', style: TextStyle(color: ZColors.rojo)),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _busy ? null : () => _review(true),
            child: const Text('Verificar'),
          ),
        ]),
      ]),
    );
  }
}
