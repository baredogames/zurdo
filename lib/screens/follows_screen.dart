import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/person_tile.dart';

/// A quién sigue una persona y quién la sigue, en dos pestañas.
class FollowsScreen extends StatelessWidget {
  const FollowsScreen({
    super.key,
    required this.userId,
    required this.handle,
    this.verSeguidores = false,
  });
  final String userId;
  final String handle;

  /// Abre directamente la pestaña «Seguidores».
  final bool verSeguidores;

  @override
  Widget build(BuildContext context) {
    final esMio = userId == ZurdoService.instance.uid;
    return DefaultTabController(
      length: 2,
      initialIndex: verSeguidores ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: Text('@$handle', style: zTitle(20)),
          bottom: const TabBar(tabs: [Tab(text: 'Siguiendo'), Tab(text: 'Seguidores')]),
        ),
        body: TabBarView(children: [
          _PeopleList(
            userId: userId,
            lista: ListaPersonas.siguiendo,
            emptyText: esMio ? 'Aún no sigues a nadie.' : 'Aún no sigue a nadie.',
          ),
          _PeopleList(
            userId: userId,
            lista: ListaPersonas.seguidores,
            emptyText: esMio ? 'Aún no te sigue nadie.' : 'Aún no tiene seguidores.',
          ),
        ]),
      ),
    );
  }
}

/// Lista que va cargando más personas al bajar.
class _PeopleList extends StatefulWidget {
  const _PeopleList({required this.userId, required this.lista, required this.emptyText});
  final String userId;
  final ListaPersonas lista;
  final String emptyText;

  @override
  State<_PeopleList> createState() => _PeopleListState();
}

class _PeopleListState extends State<_PeopleList> with AutomaticKeepAliveClientMixin {
  final _service = ZurdoService.instance;
  List<Map<String, dynamic>> _people = const [];
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool _hayMas = true;
  bool _cargando = false;
  bool _error = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar({bool desdeCero = false}) async {
    if (_cargando) return;
    _cargando = true;
    // Sin cursor se lee desde el principio: se sustituye la lista, no se repite.
    final empezar = desdeCero || _cursor == null;
    try {
      final r = await _service.peoplePage(widget.userId, widget.lista,
          despuesDe: empezar ? null : _cursor);
      if (!mounted) return;
      setState(() {
        _people = empezar ? r.personas : [..._people, ...r.personas];
        _cursor = r.cursor;
        _hayMas = r.cursor != null;
        _error = false;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      _cargando = false;
    }
  }

  void _reintentar() {
    setState(() => _error = false);
    _cargar();
  }

  /// Última fila: carga la página siguiente en cuanto asoma en pantalla.
  Widget _pie() {
    if (_error) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          const Text('No se ha podido cargar la lista.', style: TextStyle(color: ZColors.gris)),
          TextButton(onPressed: _reintentar, child: const Text('Reintentar')),
        ]),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cargar();
    });
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: CircularProgressIndicator()),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ValueListenableBuilder<Set<String>>(
      valueListenable: _service.blocked,
      builder: (context, blocked, _) {
        final list = _people.where((u) => !blocked.contains(u['id'])).toList();
        final conPie = _hayMas || _error;
        return RefreshIndicator(
          onRefresh: () => _cargar(desdeCero: true),
          child: list.isEmpty && !conPie
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(32),
                  children: [
                    Text(widget.emptyText,
                        textAlign: TextAlign.center, style: const TextStyle(color: ZColors.gris)),
                  ],
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: list.length + (conPie ? 1 : 0),
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) => i == list.length
                      ? _pie()
                      : PersonTile(key: ValueKey(list[i]['id']), user: list[i], marcarTeSigue: true),
                ),
        );
      },
    );
  }
}
