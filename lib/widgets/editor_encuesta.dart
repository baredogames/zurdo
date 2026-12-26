import 'package:flutter/material.dart';

import '../models/encuesta.dart';
import '../theme.dart';

/// Encuesta que se escribe al publicar: de 2 a 4 opciones y cuánto dura.
class EditorEncuesta extends StatefulWidget {
  const EditorEncuesta({super.key, required this.alCambiar, required this.alQuitar, this.activo = true});
  final ValueChanged<EncuestaNueva> alCambiar;
  final VoidCallback alQuitar;
  final bool activo;

  static const vacia = EncuestaNueva(opciones: ['', ''], dias: 1);

  @override
  State<EditorEncuesta> createState() => _EditorEncuestaState();
}

class _EditorEncuestaState extends State<EditorEncuesta> {
  final _opciones = [TextEditingController(), TextEditingController()];
  int _dias = 1;

  @override
  void dispose() {
    for (final c in _opciones) {
      c.dispose();
    }
    super.dispose();
  }

  void _avisar() => widget.alCambiar(EncuestaNueva(opciones: [for (final c in _opciones) c.text], dias: _dias));

  void _quitar(int i) {
    final c = _opciones[i];
    setState(() => _opciones.removeAt(i));
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
    _avisar();
  }

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
        decoration: BoxDecoration(border: Border.all(color: ZColors.linea), borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Encuesta', style: TextStyle(fontWeight: FontWeight.w600))),
            IconButton(
              tooltip: 'Quitar encuesta',
              onPressed: widget.activo ? widget.alQuitar : null,
              icon: const Icon(Icons.close, size: 20),
            ),
          ]),
          for (var i = 0; i < _opciones.length; i++)
            Padding(
              key: ObjectKey(_opciones[i]),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextField(
                    controller: _opciones[i],
                    enabled: widget.activo,
                    maxLength: Encuesta.maxCaracteres,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(labelText: 'Opción ${i + 1}', isDense: true, counterText: ''),
                    onChanged: (_) => _avisar(),
                  ),
                ),
                if (_opciones.length > Encuesta.minOpciones)
                  IconButton(
                    tooltip: 'Quitar opción ${i + 1}',
                    onPressed: widget.activo ? () => _quitar(i) : null,
                    icon: Icon(Icons.remove_circle_outline, size: 20, color: ZColors.gris),
                  )
                else
                  const SizedBox(width: 8),
              ]),
            ),
          if (_opciones.length < Encuesta.maxOpciones)
            TextButton.icon(
              onPressed: widget.activo
                  ? () {
                      setState(() => _opciones.add(TextEditingController()));
                      _avisar();
                    }
                  : null,
              style: TextButton.styleFrom(foregroundColor: ZColors.morado),
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Añadir opción'),
            ),
          const SizedBox(height: 4),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Dura', style: TextStyle(color: ZColors.gris)),
            for (final d in Encuesta.duraciones)
              ChoiceChip(
                label: Text(d == 1 ? '1 día' : '$d días'),
                selected: _dias == d,
                onSelected: widget.activo
                    ? (_) {
                        setState(() => _dias = d);
                        _avisar();
                      }
                    : null,
              ),
          ]),
          const SizedBox(height: 6),
          Text('Escribe la pregunta arriba. Una vez publicada, ni la pregunta ni la encuesta se pueden cambiar.',
              style: TextStyle(color: ZColors.gris, fontSize: 13)),
        ]),
      );
}
