import 'package:flutter/material.dart';

import '../models/encuesta.dart';
import '../models/post.dart';
import '../services/encuestas.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';

/// Encuesta de una publicación: se vota una vez y entonces se ven los resultados.
class EncuestaCard extends StatefulWidget {
  EncuestaCard({required this.post}) : super(key: ValueKey('encuesta_${post.id}'));
  final Post post;

  @override
  State<EncuestaCard> createState() => _EncuestaCardState();
}

class _EncuestaCardState extends State<EncuestaCard> {
  EstadoEncuesta? _estado;
  bool _error = false;
  bool _votando = false;
  int? _elegida;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    if (_error) setState(() => _error = false);
    try {
      final e = await EncuestasService.instance.estado(widget.post);
      if (mounted) setState(() => _estado = e);
    } catch (e) {
      debugPrint('Encuesta: $e');
      if (mounted) setState(() => _error = true);
    }
  }

  Future<void> _votar() async {
    final m = ScaffoldMessenger.maybeOf(context);
    setState(() => _votando = true);
    try {
      final e = await EncuestasService.instance.votar(widget.post, _elegida!);
      if (mounted) setState(() => _estado = e);
    } catch (e) {
      m?.showSnackBar(SnackBar(content: Text(e is ZurdoException ? e.message : 'No se pudo votar. Inténtalo de nuevo')));
      if (mounted) await _cargar();
    } finally {
      if (mounted) setState(() => _votando = false);
    }
  }

  @override
  Widget build(BuildContext context) => EncuestaVista(
        encuesta: widget.post.encuesta!,
        estado: _estado,
        error: _error,
        votando: _votando,
        elegida: _elegida,
        alElegir: (i) => setState(() => _elegida = i),
        alVotar: _votar,
        alReintentar: _cargar,
      );
}

/// Solo el dibujo, sin Firebase (para poder probarlo).
class EncuestaVista extends StatelessWidget {
  const EncuestaVista({
    super.key,
    required this.encuesta,
    required this.estado,
    this.error = false,
    this.votando = false,
    this.elegida,
    this.alElegir,
    this.alVotar,
    this.alReintentar,
  });

  final Encuesta encuesta;

  /// Null mientras carga.
  final EstadoEncuesta? estado;
  final bool error;
  final bool votando;
  final int? elegida;
  final ValueChanged<int>? alElegir;
  final VoidCallback? alVotar;
  final VoidCallback? alReintentar;

  @override
  Widget build(BuildContext context) {
    final votos = estado?.votos;
    final gris = TextStyle(color: ZColors.gris, fontSize: 13);
    final puede = estado != null && votos == null && !votando;
    final total = votos?.fold(0, (int a, b) => a + b);
    final resta = estado?.terminada == true ? 'Encuesta terminada' : tiempoRestante(encuesta.termina);
    final porciento = votos == null ? null : porcentajes(votos);
    final mayor = votos == null ? 0 : votos.reduce((a, b) => a > b ? a : b);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < encuesta.opciones.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: porciento != null
              ? _resultado(i, porciento[i], gana: mayor > 0 && votos![i] == mayor)
              : _opcion(i, puede ? () => alElegir?.call(i) : null),
        ),
      if (error)
        Row(children: [
          Flexible(child: Text('No se pudo cargar la encuesta.', style: gris)),
          TextButton(onPressed: alReintentar, child: const Text('Reintentar')),
        ])
      else if (porciento == null)
        Row(children: [
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(88, 38)),
            onPressed: puede && elegida != null ? alVotar : null,
            child: votando
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Votar'),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text('$resta · Voto secreto, no se puede cambiar', style: gris)),
        ])
      else
        Text('${total == 1 ? '1 voto' : '$total votos'} · $resta', style: gris),
    ]);
  }

  Widget _opcion(int i, VoidCallback? alTocar) {
    final activa = elegida == i;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: activa,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        // Mientras carga también se queda el toque: no abre la publicación sin querer.
        onTap: alTocar ?? () {},
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            border: Border.all(color: activa ? ZColors.morado : ZColors.linea, width: activa ? 2 : 1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            Icon(activa ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 20, color: activa ? ZColors.morado : ZColors.gris),
            const SizedBox(width: 8),
            Expanded(child: Text(encuesta.opciones[i], style: const TextStyle(fontSize: 15))),
          ]),
        ),
      ),
    );
  }

  Widget _resultado(int i, int pc, {required bool gana}) {
    final mia = estado?.miVoto == i;
    final estilo = TextStyle(fontSize: 15, fontWeight: gana ? FontWeight.w700 : FontWeight.w400);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(children: [
        Positioned.fill(child: ColoredBox(color: ZColors.crema)),
        Positioned.fill(
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: pc / 100,
            child: ColoredBox(color: ZColors.morado.withValues(alpha: gana ? 0.35 : 0.18)),
          ),
        ),
        Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(children: [
            Expanded(child: Text(encuesta.opciones[i], style: estilo)),
            if (mia)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(Icons.check_circle, size: 18, color: ZColors.morado, semanticLabel: 'Tu voto'),
              ),
            const SizedBox(width: 8),
            Text('$pc %', style: estilo),
          ]),
        ),
      ]),
    );
  }
}
