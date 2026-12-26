import 'package:flutter/material.dart';

import '../models/insignia.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';

/// Explica una insignia al tocarla.
void explicarInsignia(BuildContext context, Insignia i) => showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            IconoInsignia(i, size: 48),
            const SizedBox(height: 12),
            Text(i.nombre, style: zTitle(20)),
            const SizedBox(height: 6),
            Text(i.explicacion, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.35)),
            const SizedBox(height: 10),
            Text('Es una insignia de participación: no significa que la cuenta esté verificada.',
                textAlign: TextAlign.center, style: TextStyle(color: ZColors.gris, fontSize: 13)),
          ]),
        ),
      ),
    );

/// Cuadradito de color con un icono. La verificación es redonda y con ✔.
class IconoInsignia extends StatelessWidget {
  const IconoInsignia(this.insignia, {super.key, this.size = 16});
  final Insignia insignia;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: insignia.color, borderRadius: BorderRadius.circular(size * 0.28)),
        child: Icon(insignia.icono, size: size * 0.72, color: Colors.white, semanticLabel: 'Insignia ${insignia.nombre}'),
      );
}

/// La insignia principal de un perfil ya leído, con el hueco que la separa del nombre.
/// No ocupa nada si no tiene.
class InsigniaDePerfil extends StatelessWidget {
  const InsigniaDePerfil({super.key, required this.user});
  final Map<String, dynamic>? user;

  @override
  Widget build(BuildContext context) {
    final i = Insignia.de(user).firstOrNull;
    if (i == null) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => explicarInsignia(context, i),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 3, 2, 3),
        child: IconoInsignia(i),
      ),
    );
  }
}

/// Lo mismo cuando solo se conoce el uid. Va siempre al lado de un UserAvatar de la misma
/// persona: Firestore comparte la escucha del mismo documento, así que no gasta lecturas.
class InsigniaDeUsuario extends StatefulWidget {
  const InsigniaDeUsuario({super.key, required this.userId});
  final String userId;

  @override
  State<InsigniaDeUsuario> createState() => _InsigniaDeUsuarioState();
}

class _InsigniaDeUsuarioState extends State<InsigniaDeUsuario> {
  late var _user = ZurdoService.instance.user(widget.userId);

  @override
  void didUpdateWidget(covariant InsigniaDeUsuario old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId) _user = ZurdoService.instance.user(widget.userId);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        // Con otra persona, que no se vea ni un momento la insignia de la anterior.
        key: ValueKey(widget.userId),
        stream: _user,
        builder: (_, snap) => InsigniaDePerfil(user: snap.data),
      );
}

/// Todas las insignias de un perfil, con su nombre.
class InsigniasPerfil extends StatelessWidget {
  const InsigniasPerfil({super.key, required this.user});
  final Map<String, dynamic>? user;

  @override
  Widget build(BuildContext context) {
    final todas = Insignia.de(user);
    if (todas.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final i in todas)
          Material(
            color: ZColors.crema,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => explicarInsignia(context, i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconoInsignia(i, size: 18),
                  const SizedBox(width: 6),
                  Text(i.nombre, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
