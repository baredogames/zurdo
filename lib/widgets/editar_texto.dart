import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';

/// Diálogo para editar el texto de una publicación o un comentario. Devuelve true
/// si se guardó. [guardar] hace el cambio; si falla, el error sale en el diálogo.
Future<bool> editarTexto(
  BuildContext context, {
  required String titulo,
  required String inicial,
  required int maxChars,
  required Future<void> Function(String texto) guardar,
  bool puedeQuedarVacio = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _EditarTexto(
      titulo: titulo,
      inicial: inicial,
      maxChars: maxChars,
      guardar: guardar,
      puedeQuedarVacio: puedeQuedarVacio,
    ),
  );
  return ok ?? false;
}

class _EditarTexto extends StatefulWidget {
  const _EditarTexto({
    required this.titulo,
    required this.inicial,
    required this.maxChars,
    required this.guardar,
    required this.puedeQuedarVacio,
  });
  final String titulo;
  final String inicial;
  final int maxChars;
  final Future<void> Function(String texto) guardar;
  final bool puedeQuedarVacio;

  @override
  State<_EditarTexto> createState() => _EditarTextoState();
}

class _EditarTextoState extends State<_EditarTexto> {
  late final _texto = TextEditingController(text: widget.inicial);
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.guardar(_texto.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Editar: $e');
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = e is ZurdoException ? e.message : 'No se pudo guardar. Inténtalo de nuevo.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: SizedBox(
        width: 480,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _texto,
          builder: (context, v, _) {
            final n = v.text.trim().length;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              TextField(
                controller: _texto,
                autofocus: true,
                minLines: 3,
                maxLines: 10,
                enabled: !_guardando,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
              const SizedBox(height: 6),
              Text('$n / ${widget.maxChars}',
                  style: TextStyle(fontSize: 12, color: n > widget.maxChars ? ZColors.rojo : ZColors.gris)),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_error!, style: const TextStyle(color: ZColors.rojo)),
                  ),
                ),
            ]);
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _texto,
          builder: (context, v, _) {
            final n = v.text.trim().length;
            final valido = n <= widget.maxChars && (n > 0 || widget.puedeQuedarVacio);
            return FilledButton(
              onPressed: _guardando || !valido ? null : _guardar,
              child: _guardando
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Guardar'),
            );
          },
        ),
      ],
    );
  }
}
