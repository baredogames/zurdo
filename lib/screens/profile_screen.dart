import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/insignia.dart';
import '../services/exportar.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/insignias.dart';
import '../widgets/post_tile.dart';
import '../widgets/zurdo_logo.dart';
import 'chat_screen.dart';
import 'follows_screen.dart';
import 'guardados_screen.dart';
import 'settings_screen.dart';
import 'package:image_picker/image_picker.dart';

const _meses = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
];

bool _esColaborador(Map<String, dynamic> u) =>
    (u['insignias'] as List?)?.contains(Insignia.colaborador.name) ?? false;

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.userId, this.showBack = false, this.visible = true});
  final String userId;
  final bool showBack;

  /// false en la pestaña «Perfil» mientras se ve otra: se monta al arrancar la app.
  final bool visible;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _service = ZurdoService.instance;
  late final _user = _service.user(widget.userId);
  late final _posts = _service.userPosts(widget.userId);
  late final _following = _service.isFollowing(widget.userId);
  late final _mutual = _service.isMutual(widget.userId);

  bool get _isMe => widget.userId == _service.uid;
  bool _subiendoFoto = false;
  bool _subiendoPortada = false;

  /// Null hasta que llega, o si no se pudo contar: entonces no se muestra.
  int? _publicaciones;

  @override
  void initState() {
    super.initState();
    if (widget.visible) _contar();
  }

  @override
  void didUpdateWidget(covariant ProfileScreen old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) _contar();
  }

  /// Una vez cada vez que se abre el perfil, nunca al redibujar: gasta lecturas.
  Future<void> _contar() async {
    final n = await _service.contarPublicaciones(widget.userId);
    if (mounted && n != null) setState(() => _publicaciones = n);
  }

  /// Cambia o quita la foto de perfil o, si [portada] es true, la de arriba del perfil.
  Future<void> _cambiarFoto(bool tieneFoto, {bool portada = false}) async {
    XFile? elegida;
    final accion = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: Text(portada ? 'Elegir foto de portada' : 'Elegir foto de la galería'),
            onTap: () async {
              // Safari exige abrir el selector justo al tocar
              elegida = await _service.pickImage();
              if (ctx.mounted) Navigator.pop(ctx, 'elegir');
            },
          ),
          if (tieneFoto)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(portada ? 'Quitar foto de portada' : 'Quitar foto'),
              onTap: () => Navigator.pop(ctx, 'quitar'),
            ),
        ]),
      ),
    );
    if (accion == null) return;
    try {
      if (accion == 'quitar') {
        await (portada ? _service.removeCoverPhoto() : _service.removeProfilePhoto());
        return;
      }
      final file = elegida;
      if (file == null) return;
      if (!mounted) return;
      setState(() => portada ? _subiendoPortada = true : _subiendoFoto = true);
      await (portada ? _service.setCoverPhoto(file) : _service.setProfilePhoto(file));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => portada ? _subiendoPortada = false : _subiendoFoto = false);
    }
  }

  Future<void> _editar(Map<String, dynamic> u) async {
    final name = TextEditingController(text: u['name'] as String? ?? '');
    final bio = TextEditingController(text: u['bio'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editar perfil'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Nombre')),
          const SizedBox(height: 12),
          TextField(
            controller: bio,
            maxLength: 160,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Biografía'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await _service.updateProfile(name: name.text, bio: bio.text);
    }
  }

  Future<void> _colaborador(String handle, bool dar) async {
    final m = ScaffoldMessenger.of(context);
    try {
      await _service.darColaborador(widget.userId, dar);
      m.showSnackBar(SnackBar(
          content: Text(dar ? '@$handle ya tiene la insignia de Colaborador' : 'Insignia retirada a @$handle')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  void _verPersonas(String handle, {required bool seguidores}) =>
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => FollowsScreen(
              userId: widget.userId, handle: handle, verSeguidores: seguidores)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<Map<String, dynamic>?>(
        stream: _user,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final u = snap.data!;
          final name = u['name'] as String? ?? '';
          final handle = u['handle'] as String? ?? '';
          final bio = u['bio'] as String? ?? '';
          final photoUrl = u['photoUrl'] as String?;
          final coverUrl = u['coverUrl'] as String?;
          final badge = badgeFor(u, size: 20);
          final joined = (u['createdAt'] as Timestamp?)?.toDate();

          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // La cabecera mide lo justo para que la foto y su botón de cámara queden
            // dentro: en Flutter lo que sobresale de un Stack no recibe toques.
            // 148 + 48: en el móvil los botones ocupan 48 px de alto, no 40.
            SizedBox(
              width: double.infinity,
              height: 196,
              child: Stack(children: [
              _Portada(url: coverUrl, subiendo: _subiendoPortada),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    if (widget.showBack)
                      IconButton.filled(
                        style: IconButton.styleFrom(backgroundColor: Colors.black54),
                        tooltip: 'Volver',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                    const Spacer(),
                    if (_isMe) ...[
                      IconButton.filled(
                        style: IconButton.styleFrom(backgroundColor: Colors.black54),
                        tooltip: 'Cambiar foto de portada',
                        onPressed: _subiendoPortada
                            ? null
                            : () => _cambiarFoto(coverUrl != null, portada: true),
                        icon: const Icon(Icons.image_outlined, color: Colors.white),
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (handle.isNotEmpty) ...[
                      Builder(
                        builder: (btn) => IconButton.filled(
                          style: IconButton.styleFrom(backgroundColor: Colors.black54),
                          tooltip: 'Compartir perfil',
                          onPressed: () =>
                              compartirPerfil(btn, name: name, handle: handle, esMio: _isMe),
                          icon: const Icon(Icons.share_outlined, color: Colors.white),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (_isMe) ...[
                      IconButton.filled(
                        style: IconButton.styleFrom(backgroundColor: Colors.black54),
                        tooltip: 'Guardados',
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => const GuardadosScreen())),
                        icon: const Icon(Icons.bookmark_border, color: Colors.white),
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (_isMe)
                      IconButton.filled(
                        style: IconButton.styleFrom(backgroundColor: Colors.black54),
                        tooltip: 'Ajustes',
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
                        icon: const Icon(Icons.settings_outlined, color: Colors.white),
                      )
                    else
                      ValueListenableBuilder<Set<String>>(
                        valueListenable: _service.blocked,
                        builder: (context, blocked, _) {
                          final isBlocked = blocked.contains(widget.userId);
                          return PopupMenuButton<String>(
                            tooltip: 'Más opciones',
                            icon: const CircleAvatar(
                              backgroundColor: Colors.black54,
                              child: Icon(Icons.more_vert, color: Colors.white),
                            ),
                            onSelected: (v) {
                              if (v == 'v') {
                                _service.removeVerification(widget.userId);
                              } else if (v == 'c') {
                                _colaborador(handle, !_esColaborador(u));
                              } else if (isBlocked) {
                                _service.unblock(widget.userId);
                              } else {
                                confirmBlock(context, widget.userId, handle);
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'b',
                                child: Text(isBlocked ? 'Desbloquear a @$handle' : 'Bloquear a @$handle'),
                              ),
                              // Las cuentas oficiales pueden retirar la insignia de verificada.
                              if (u['verified'] == true &&
                                  _service.officialIds.value.contains(_service.uid))
                                const PopupMenuItem(value: 'v', child: Text('Quitar verificación')),
                              if (_service.soyZurdo.value)
                                PopupMenuItem(
                                  value: 'c',
                                  child: Text(_esColaborador(u)
                                      ? 'Quitar insignia de Colaborador'
                                      : 'Dar insignia de Colaborador'),
                                ),
                            ],
                          );
                        },
                      ),
                  ]),
                ),
              ),
              Positioned(
                left: 16,
                top: 92,
                // Solo el icono de la cámara cambia la foto; tocar el círculo no hace nada.
                child: Stack(clipBehavior: Clip.none, children: [
                    Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: ZColors.fondo),
                      padding: const EdgeInsets.all(4),
                      child: Avatar(name: name, handle: handle, radius: 40, photoUrl: photoUrl),
                    ),
                    if (_subiendoFoto)
                      const Positioned.fill(
                        child: Padding(
                          padding: EdgeInsets.all(4),
                          child: CircleAvatar(
                            backgroundColor: Colors.black45,
                            child: CircularProgressIndicator(color: Colors.white),
                          ),
                        ),
                      )
                    else if (_isMe)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Tooltip(
                          message: 'Cambiar foto de perfil',
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => _cambiarFoto(photoUrl != null),
                              // Zona táctil de 42 px alrededor del icono para acertar con el dedo.
                              child: Padding(
                                padding: EdgeInsets.all(6),
                                child: CircleAvatar(
                                  radius: 15,
                                  backgroundColor: ZColors.moradoMarca,
                                  child: Icon(Icons.photo_camera, size: 16, color: Colors.white),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ]),
              ),
              Positioned(
                right: 16,
                top: 148,
                child: _isMe
                    ? OutlinedButton(onPressed: () => _editar(u), child: const Text('Editar perfil'))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                      // Mensaje privado: solo si os seguís los dos y no está bloqueado.
                      ValueListenableBuilder<Set<String>>(
                        valueListenable: _service.blocked,
                        builder: (context, blocked, _) => StreamBuilder<bool>(
                          stream: _mutual,
                          builder: (context, s) => (s.data ?? false) && !blocked.contains(widget.userId)
                              ? Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: IconButton.outlined(
                                    // 40 px como el botón Seguir, para no salirse de la cabecera.
                                    style: IconButton.styleFrom(
                                      fixedSize: const Size(40, 40),
                                      minimumSize: const Size(40, 40),
                                      padding: EdgeInsets.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    iconSize: 20,
                                    tooltip: 'Enviar mensaje',
                                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                                        builder: (_) => ChatScreen(otherId: widget.userId))),
                                    icon: const Icon(Icons.mail_outline),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                      StreamBuilder<bool>(
                        stream: _following,
                        builder: (context, s) {
                          final following = s.data ?? false;
                          return following
                              ? OutlinedButton(
                                  onPressed: () => _service.toggleFollow(widget.userId),
                                  child: const Text('Siguiendo'))
                              : FilledButton(
                                  style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
                                  onPressed: () => _service.toggleFollow(widget.userId),
                                  child: const Text('Seguir'));
                        },
                      ),
                    ]),
              ),
            ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(name, style: zTitle(22), overflow: TextOverflow.ellipsis)),
                  if (badge != null) ...[const SizedBox(width: 6), badge],
                ]),
                Text('@$handle', style: TextStyle(color: ZColors.gris)),
                InsigniasPerfil(user: u),
                if (bio.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(bio, style: const TextStyle(fontSize: 15, height: 1.35)),
                ],
                if (joined != null) ...[
                  const SizedBox(height: 8),
                  Text('Se unió en ${_meses[joined.month - 1]} de ${joined.year}',
                      style: TextStyle(color: ZColors.gris)),
                ],
                const SizedBox(height: 2),
                // Wrap: en móviles estrechos los tres no caben en una línea.
                Wrap(spacing: 18, children: [
                  _Count(
                    n: u['following'],
                    label: 'Siguiendo',
                    onTap: () => _verPersonas(handle, seguidores: false),
                  ),
                  _Count(
                    n: u['followers'],
                    label: 'Seguidores',
                    onTap: () => _verPersonas(handle, seguidores: true),
                  ),
                  if (_publicaciones case final n?) _Count(n: n, label: n == 1 ? 'Publicación' : 'Publicaciones'),
                ]),
                // En el perfil oficial de @zurdo: cuántas personas hay en Zurdo.
                if (handle == 'zurdo') const _TotalUsuarios(),
              ]),
            ),
            const SizedBox(height: 4),
            const Divider(height: 1),
            Expanded(
              child: ValueListenableBuilder<Set<String>>(
                valueListenable: _service.blocked,
                builder: (context, blocked, _) => blocked.contains(widget.userId)
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text('Has bloqueado a esta persona',
                              style: TextStyle(color: ZColors.gris)),
                          TextButton(
                            onPressed: () => _service.unblock(widget.userId),
                            child: const Text('Desbloquear'),
                          ),
                        ]),
                      )
                    : PostList(
                        stream: _posts,
                        emptyText: _isMe
                            ? 'Aún no has publicado nada.\nTu primer zurdazo aparecerá aquí.'
                            : 'Sin publicaciones.',
                      ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// Parte de arriba del perfil: la foto de portada o, si no hay, el dibujo cubista.
class _Portada extends StatelessWidget {
  const _Portada({required this.url, required this.subiendo});
  final String? url;
  final bool subiendo;

  static const _alto = 140.0;

  @override
  Widget build(BuildContext context) {
    final foto = url;
    return SizedBox(
      width: double.infinity,
      height: _alto,
      child: Stack(fit: StackFit.expand, children: [
        if (foto == null)
          const CubistBanner(height: _alto)
        else
          GestureDetector(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                fullscreenDialog: true, builder: (_) => PhotoViewer(urls: [foto]))),
            child: Image.network(
              foto,
              webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
              fit: BoxFit.cover,
              cacheWidth: 1600,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : ColoredBox(color: ZColors.linea),
              errorBuilder: (_, __, ___) => const CubistBanner(height: _alto),
            ),
          ),
        if (subiendo)
          const ColoredBox(
            color: Colors.black45,
            child: Center(child: CircularProgressIndicator(color: Colors.white)),
          ),
      ]),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.n, required this.label, this.onTap});
  final dynamic n;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          // Más alto que el texto, para acertar con el dedo.
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text.rich(TextSpan(children: [
            TextSpan(
                text: '${(n as num?)?.toInt() ?? 0} ',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: label, style: TextStyle(color: ZColors.gris)),
          ])),
        ),
      );
}

/// «N personas en Zurdo», con una consulta de conteo.
class _TotalUsuarios extends StatelessWidget {
  const _TotalUsuarios();

  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
        future: ZurdoService.instance.totalUsers(),
        builder: (context, snap) {
          final n = snap.data;
          if (n == null || n == 0) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Icon(Icons.groups_outlined, size: 18, color: ZColors.morado),
              const SizedBox(width: 6),
              Text(n == 1 ? '1 persona en Zurdo' : '${formatearNumero(n)} personas en Zurdo',
                  style: TextStyle(color: ZColors.gris)),
            ]),
          );
        },
      );
}

/// 12345 → «12.345».
String formatearNumero(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
