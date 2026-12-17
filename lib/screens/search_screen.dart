import 'dart:async';

import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/person_tile.dart';

/// Buscar personas por su @usuario para ver su perfil y seguirlas.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _service = ZurdoService.instance;
  final _query = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _results = const [];
  bool _buscando = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _buscar(q));
  }

  Future<void> _buscar(String q) async {
    setState(() => _buscando = true);
    try {
      final r = await _service.searchUsers(q);
      if (mounted && q == _query.text) setState(() => _results = r);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Buscar', style: zTitle(22)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              controller: _query,
              onChanged: _onChanged,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: 'Buscar por @usuario',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              ),
            ),
          ),
        ),
      ),
      body: ValueListenableBuilder<Set<String>>(
        valueListenable: _service.blocked,
        builder: (context, blocked, _) {
          final list = _results.where((u) => !blocked.contains(u['id'])).toList();
          if (_buscando && list.isEmpty) return const Center(child: CircularProgressIndicator());
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  _query.text.trim().isEmpty
                      ? 'Escribe el @usuario de alguien para encontrarle y seguirle.'
                      : 'No hay nadie con ese usuario.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: ZColors.gris),
                ),
              ),
            );
          }
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) =>
                PersonTile(key: ValueKey(list[i]['id']), user: list[i]),
          );
        },
      ),
    );
  }
}
