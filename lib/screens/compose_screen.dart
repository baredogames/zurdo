import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';

class ComposeScreen extends StatefulWidget {
  const ComposeScreen({super.key});

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  final _text = TextEditingController();
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _publicar() async {
    setState(() => _enviando = true);
    try {
      await ZurdoService.instance.publish(_text.text);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        setState(() => _enviando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const max = ZurdoService.maxChars;
    final len = _text.text.trim().length;
    final remaining = max - len;
    final color = remaining < 0
        ? ZColors.rojo
        : remaining <= 20
            ? const Color(0xFFB8860B)
            : ZColors.morado;
    final canPost = len > 0 && remaining >= 0 && !_enviando;

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 100,
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar', style: TextStyle(color: ZColors.tinta, fontSize: 16)),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: canPost ? _publicar : null,
              style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
              child: const Text('Publicar'),
            ),
          ),
        ],
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _text,
                autofocus: true,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: const TextStyle(fontSize: 19, height: 1.4),
                decoration: const InputDecoration(
                  hintText: '¿Qué está pasando?',
                  border: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              const Spacer(),
              Text('$remaining', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
              const SizedBox(width: 10),
              SizedBox(
                width: 120,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: (len / max).clamp(0.0, 1.0),
                    minHeight: 6,
                    color: color,
                    backgroundColor: ZColors.linea,
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
