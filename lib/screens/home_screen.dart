import 'package:flutter/material.dart';

import '../services/compartir.dart';
import '../services/enlaces.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/espacios_bar.dart';
import '../widgets/post_tile.dart';
import '../widgets/zurdo_logo.dart';
import 'chats_screen.dart';
import 'compose_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'search_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  late final _unread = ZurdoService.instance.unreadCount();

  /// Tocar otra vez «Inicio» sube el timeline y enseña lo nuevo.
  final _volverArriba = AvisoVolverArriba();

  @override
  void initState() {
    super.initState();
    ZurdoService.instance.startSession();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _abrirEnlace();
      _abrirCompartido();
    });
    compartidoPendiente.addListener(_abrirCompartido);
  }

  /// Si se compartió algo con Zurdo desde otra app, abre el editor con ello.
  void _abrirCompartido() {
    final c = compartidoPendiente.value;
    if (c == null || !mounted) return;
    compartidoPendiente.value = null;
    compartidoAbierto();
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ComposeScreen(compartido: c), fullscreenDialog: true));
  }

  /// Si se llegó con un enlace de perfil (/u/usuario), lo abre encima del inicio.
  Future<void> _abrirEnlace() async {
    final handle = perfilPendiente;
    if (handle == null || !mounted) return;
    perfilPendiente = null;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final id = await ZurdoService.instance.userIdByHandle(handle);
      if (!mounted) return;
      if (id == null) {
        messenger.showSnackBar(SnackBar(content: Text('No existe ninguna cuenta @$handle')));
      } else {
        await navigator.push(
            MaterialPageRoute<void>(builder: (_) => ProfileScreen(userId: id, showBack: true)));
      }
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo abrir el perfil de @$handle')));
    }
    limpiarDireccion();
  }

  @override
  void dispose() {
    _volverArriba.dispose();
    compartidoPendiente.removeListener(_abrirCompartido);
    ZurdoService.instance.endSession();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _FeedPage(volverArriba: _volverArriba),
      const SearchScreen(),
      NotificationsScreen(visible: _tab == 2),
      ProfileScreen(userId: ZurdoService.instance.uid, visible: _tab == 3),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      floatingActionButton: _tab == 0 || _tab == 3
          ? FloatingActionButton(
              backgroundColor: ZColors.rojo,
              foregroundColor: Colors.white,
              shape: const CircleBorder(),
              tooltip: 'Publicar',
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const ComposeScreen(), fullscreenDialog: true)),
              child: const Icon(Icons.add, size: 30),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          if (i == 0 && _tab == 0) _volverArriba.avisar();
          setState(() => _tab = i);
          if (i == 2) ZurdoService.instance.markAllRead();
        },
        backgroundColor: ZColors.fondo,
        indicatorColor: ZColors.crema,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Inicio'),
          const NavigationDestination(icon: Icon(Icons.search), label: 'Buscar'),
          NavigationDestination(
            icon: StreamBuilder<int>(
              stream: _unread,
              builder: (context, s) {
                final n = s.data ?? 0;
                return Badge(
                  isLabelVisible: n > 0,
                  backgroundColor: ZColors.rojo,
                  label: Text(n > 9 ? '9+' : '$n'),
                  child: const Icon(Icons.notifications_none),
                );
              },
            ),
            selectedIcon: const Icon(Icons.notifications),
            label: 'Avisos',
          ),
          const NavigationDestination(
              icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Perfil'),
        ],
      ),
    );
  }
}

class _FeedPage extends StatefulWidget {
  const _FeedPage({required this.volverArriba});
  final AvisoVolverArriba volverArriba;

  @override
  State<_FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<_FeedPage> {
  final _service = ZurdoService.instance;
  late final _feed = _service.feed();
  late final _pinned = _service.pinnedPost();
  late final _following = _service.followingIds();
  late final _unreadChats = _service.unreadChats();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: Row(children: [
            const ZurdoLogo(size: 30),
            const SizedBox(width: 10),
            Text('Zurdo', style: zTitle(24)),
          ]),
          actions: [
            const CrearEspacioBoton(),
            StreamBuilder<int>(
              stream: _unreadChats,
              builder: (context, s) {
                final n = s.data ?? 0;
                return IconButton(
                  tooltip: 'Mensajes',
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const ChatsScreen())),
                  icon: Badge(
                    isLabelVisible: n > 0,
                    backgroundColor: ZColors.rojo,
                    label: Text(n > 9 ? '9+' : '$n'),
                    child: const Icon(Icons.mail_outline, size: 26),
                  ),
                );
              },
            ),
            const SizedBox(width: 8),
          ],
          bottom: TabBar(
            indicatorColor: ZColors.rojo,
            indicatorWeight: 3,
            labelColor: ZColors.tinta,
            unselectedLabelColor: ZColors.gris,
            labelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            tabs: [Tab(text: 'Para ti'), Tab(text: 'Siguiendo')],
          ),
        ),
        // Arriba del feed, los Espacios en directo (si hay).
        body: Column(children: [
          const EspaciosBar(),
          Expanded(child: TabBarView(children: [
          PostList(
            stream: _feed,
            pinned: _pinned,
            volverArriba: widget.volverArriba,
            emptyText: 'Todavía no hay publicaciones. ¡Estrena Zurdo!',
          ),
          // «Siguiendo» siempre incluye a las cuentas oficiales: nadie empieza con el inicio vacío.
          ValueListenableBuilder<List<String>>(
            valueListenable: _service.officialIds,
            builder: (context, official, _) => StreamBuilder<List<String>>(
              stream: _following,
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final ids = {...official, ...snap.data!}.toList();
                return _FollowingList(ids: ids, volverArriba: widget.volverArriba);
              },
            ),
          ),
        ])),
        ]),
      ),
    );
  }
}

/// Recrea la consulta solo cuando cambia la lista de seguidos.
class _FollowingList extends StatefulWidget {
  const _FollowingList({required this.ids, required this.volverArriba});
  final List<String> ids;
  final AvisoVolverArriba volverArriba;

  @override
  State<_FollowingList> createState() => _FollowingListState();
}

class _FollowingListState extends State<_FollowingList> {
  late var _stream = ZurdoService.instance.followingFeed(widget.ids);

  @override
  void didUpdateWidget(covariant _FollowingList old) {
    super.didUpdateWidget(old);
    if (old.ids.join(',') != widget.ids.join(',')) {
      _stream = ZurdoService.instance.followingFeed(widget.ids);
    }
  }

  @override
  Widget build(BuildContext context) => PostList(
        stream: _stream,
        volverArriba: widget.volverArriba,
        emptyText: 'Aún no sigues a nadie. Toca el avatar de alguien para ver su perfil y seguirle.',
      );
}
