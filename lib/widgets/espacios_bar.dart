import 'package:flutter/material.dart';

import '../screens/espacio_screen.dart';
import '../services/espacios.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';

void abrirEspacio(BuildContext context, String id) => Navigator.of(context)
    .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => EspacioScreen(espacioId: id)));

/// Barra con los Espacios en directo, arriba del feed de Inicio.
/// No ocupa nada si no hay ninguno.
class EspaciosBar extends StatefulWidget {
  const EspaciosBar({super.key});

  @override
  State<EspaciosBar> createState() => _EspaciosBarState();
}

class _EspaciosBarState extends State<EspaciosBar> {
  late final _stream = EspaciosService.instance.enDirecto();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Espacio>>(
        stream: _stream,
        builder: (context, snap) {
          final lista = snap.data ?? const <Espacio>[];
          if (lista.isEmpty) return const SizedBox.shrink();
          return Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                itemCount: lista.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) => _Tarjeta(espacio: lista[i]),
              ),
            ),
            const Divider(height: 1),
          ]);
        },
      );
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.espacio});
  final Espacio espacio;

  @override
  Widget build(BuildContext context) {
    final e = espacio;
    return Material(
      color: ZColors.moradoMarca,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => abrirEspacio(context, e.id),
        child: Container(
          width: 240,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(children: [
              const Icon(Icons.graphic_eq, color: Colors.white, size: 16),
              const SizedBox(width: 6),
              const Text('EN DIRECTO',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
              const Spacer(),
              Text(e.oyentes == 1 ? '1 oyente' : '${e.oyentes} oyentes',
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
            const SizedBox(height: 4),
            Text(e.titulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
            Text('@${e.anfitrionHandle}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}

/// Botón de la barra superior para crear un Espacio. Solo lo ven las cuentas
/// verificadas u oficiales (la Cloud Function lo comprueba también).
class CrearEspacioBoton extends StatelessWidget {
  const CrearEspacioBoton({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    return StreamBuilder(
      stream: service.myProfileDoc(service.uid),
      builder: (context, snap) {
        final u = snap.data?.data();
        final puede = ZurdoService.isVerified(u) || u?['official'] == true;
        if (!puede) return const SizedBox.shrink();
        return IconButton(
          tooltip: 'Crear un Espacio',
          onPressed: () => _crear(context),
          icon: const Icon(Icons.podcasts, size: 26),
        );
      },
    );
  }

  Future<void> _crear(BuildContext context) async {
    final id = await showDialog<String>(context: context, builder: (_) => const _CrearDialogo());
    if (id != null && context.mounted) abrirEspacio(context, id);
  }
}

class _CrearDialogo extends StatefulWidget {
  const _CrearDialogo();

  @override
  State<_CrearDialogo> createState() => _CrearDialogoState();
}

class _CrearDialogoState extends State<_CrearDialogo> {
  final _titulo = TextEditingController();
  bool _creando = false;

  @override
  void dispose() {
    _titulo.dispose();
    super.dispose();
  }

  String? _error;

  Future<void> _crear() async {
    final t = _titulo.text.trim();
    if (t.isEmpty) return setState(() => _error = 'Ponle un título');
    setState(() {
      _creando = true;
      _error = null;
    });
    try {
      final id = await EspaciosService.instance.crear(t);
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) {
        setState(() {
          _creando = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Crear un Espacio'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Audio en directo. Tú das la palabra (hasta ${EspaciosService.maxPonentes} ponentes) '
              'y pueden escuchar hasta ${EspaciosService.maxOyentes} personas. No se graba.',
              style: TextStyle(color: ZColors.gris)),
          const SizedBox(height: 12),
          TextField(
            controller: _titulo,
            autofocus: true,
            maxLength: EspaciosService.maxTitulo,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: '¿De qué vais a hablar?', errorText: _error),
            onSubmitted: (_) => _crear(),
          ),
        ]),
        actions: [
          TextButton(onPressed: _creando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(110, 40)),
            onPressed: _creando ? null : _crear,
            child: _creando
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Empezar'),
          ),
        ],
      );
}
