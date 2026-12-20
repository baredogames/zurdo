import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

import '../services/espacios.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/post_tile.dart' show Avatar;

/// Sala de un Espacio: audio en directo. El anfitrión da y quita la palabra,
/// silencia y expulsa; los oyentes escuchan y pueden levantar la mano.
/// No se graba nada.
class EspacioScreen extends StatefulWidget {
  const EspacioScreen({super.key, required this.espacioId});
  final String espacioId;

  @override
  State<EspacioScreen> createState() => _EspacioScreenState();
}

class _EspacioScreenState extends State<EspacioScreen> {
  /// Los oyentes con la app en segundo plano salen solos pasado este tiempo,
  /// para no gastar minutos de LiveKit (plan gratuito: 5.000 al mes).
  static const _maxSegundoPlano = Duration(minutes: 10);

  final _service = EspaciosService.instance;
  late final AppLifecycleListener _ciclo;
  Timer? _temporizadorFondo;
  final _uid = ZurdoService.instance.uid;

  StreamSubscription<Espacio?>? _sub;
  Espacio? _e;

  Room? _room;
  EventsListener<RoomEvent>? _eventos;
  bool _conectando = true;
  bool _micro = false;
  bool _ocupado = false;

  /// Si no es null, el Espacio se acabó para esta persona y se enseña el motivo.
  String? _fin;
  String? _error;

  String get _id => widget.espacioId;
  bool get _soyAnfitrion => _e?.esAnfitrion(_uid) ?? false;
  bool get _puedoHablar => _e?.puedeHablar(_uid) ?? false;

  @override
  void initState() {
    super.initState();
    _sub = _service.espacio(_id).listen(_alCambiar, onError: (_) {});
    _ciclo = AppLifecycleListener(onHide: _alOcultar, onShow: _alMostrar);
    _conectar();
  }

  /// En segundo plano (o con la pestaña oculta en la web): los oyentes salen a los 10 minutos.
  void _alOcultar() {
    if (_puedoHablar || _fin != null) return;
    _temporizadorFondo?.cancel();
    _temporizadorFondo = Timer(_maxSegundoPlano, () {
      if (_puedoHablar || _fin != null) return;
      if (_e?.manos.contains(_uid) ?? false) unawaited(_service.bajarMano(_id).catchError((_) {}));
      _terminar('Has salido del Espacio tras 10 minutos con Zurdo en segundo plano');
    });
  }

  void _alMostrar() {
    _temporizadorFondo?.cancel();
    _temporizadorFondo = null;
  }

  @override
  void dispose() {
    _temporizadorFondo?.cancel();
    _ciclo.dispose();
    _sub?.cancel();
    _cerrarSala();
    super.dispose();
  }

  void _refrescar() {
    if (mounted) setState(() {});
  }

  Future<void> _conectar() async {
    setState(() {
      _conectando = true;
      _error = null;
    });
    try {
      final t = await _service.token(_id);
      final room = Room(roomOptions: const RoomOptions(adaptiveStream: false, dynacast: false));
      _eventos = room.createListener()
        ..on<RoomDisconnectedEvent>(_desconectado)
        ..on<ParticipantPermissionsUpdatedEvent>((ev) {
          // El anfitrión le quitó la palabra: se apaga el micro.
          if (ev.participant is LocalParticipant && !ev.permissions.canPublish) _micro = false;
          _refrescar();
        })
        ..on<AudioPlaybackStatusChanged>((_) => _refrescar())
        ..on<ActiveSpeakersChangedEvent>((_) => _refrescar())
        ..on<ParticipantConnectedEvent>((_) => _refrescar())
        ..on<ParticipantDisconnectedEvent>((_) => _refrescar())
        ..on<TrackMutedEvent>((_) => _refrescar())
        ..on<TrackUnmutedEvent>((_) => _refrescar());
      await room.connect(t.url, t.token);
      if (!mounted || _fin != null) {
        await room.disconnect();
        await room.dispose();
        return;
      }
      _room = room;
      setState(() => _conectando = false);
      // Quien crea el Espacio empieza hablando.
      if (_soyAnfitrion) await _ponerMicro(true);
    } catch (e) {
      debugPrint('Espacios: no se pudo conectar a la sala: $e');
      // Espacio lleno, límite del plan de LiveKit o cuota agotada: aviso amable.
      if (mounted) {
        setState(() {
          _conectando = false;
          _error = e is EspacioException ? e.mensaje : EspaciosService.avisoDeConexion(e);
        });
      }
    }
  }

  Future<void> _cerrarSala() async {
    final room = _room;
    _room = null;
    await _eventos?.dispose();
    _eventos = null;
    if (room != null) {
      await room.disconnect();
      await room.dispose();
    }
  }

  void _alCambiar(Espacio? e) {
    if (!mounted) return;
    if (e == null || !e.enDirecto) return _terminar('El Espacio ha terminado');
    if (e.expulsados.contains(_uid)) return _terminar('El anfitrión te ha sacado de este Espacio');
    final antes = _e;
    setState(() => _e = e);
    // Le quitaron la palabra: el micro se apaga (LiveKit ya le quitó el permiso).
    if (antes != null && antes.puedeHablar(_uid) && !e.puedeHablar(_uid) && _micro) _ponerMicro(false);
  }

  void _desconectado(RoomDisconnectedEvent ev) {
    switch (ev.reason) {
      case DisconnectReason.clientInitiated:
        return;
      case DisconnectReason.participantRemoved:
        _terminar('El anfitrión te ha sacado de este Espacio');
      case DisconnectReason.roomDeleted:
        _terminar('El Espacio ha terminado');
      default:
        if (_fin == null) _terminar('Se ha cortado la conexión con el Espacio');
    }
  }

  void _terminar(String motivo) {
    if (_fin != null) return;
    _fin = motivo;
    _micro = false;
    _cerrarSala();
    _refrescar();
  }

  Future<void> _ponerMicro(bool encendido) async {
    final yo = _room?.localParticipant;
    if (yo == null) return;
    try {
      await yo.setMicrophoneEnabled(encendido);
      setState(() => _micro = encendido);
    } catch (e) {
      debugPrint('Espacios: no se pudo usar el micrófono: $e');
      _aviso('No se pudo usar el micrófono. Revisa que Zurdo tenga permiso');
    }
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  /// Ejecuta una acción de moderación enseñando el error si falla.
  Future<void> _hacer(Future<void> Function() accion) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await accion();
    } catch (e) {
      _aviso('$e');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  /// Salir. Si sale el anfitrión, el Espacio termina para todos.
  Future<void> _salir() async {
    final nav = Navigator.of(context);
    if (_fin == null && _soyAnfitrion) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('¿Terminar el Espacio?'),
          content: const Text('Si sales, el Espacio termina para todos.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Terminar', style: TextStyle(color: ZColors.rojo)),
            ),
          ],
        ),
      );
      if (ok != true) return;
      _fin = 'Has terminado el Espacio';
      try {
        await _service.terminar(_id);
      } catch (_) {
        // Si falla, la sala se cierra igual al irse el anfitrión (webhook de LiveKit).
      }
    } else if (_fin == null && (_e?.manos.contains(_uid) ?? false)) {
      unawaited(_service.bajarMano(_id).catchError((_) {}));
    }
    await _cerrarSala();
    if (mounted) nav.pop();
  }

  // ---------------------------------------------------------------- Interfaz

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Salir',
            icon: const Icon(Icons.keyboard_arrow_down, size: 30),
            onPressed: _salir,
          ),
          title: Row(mainAxisSize: MainAxisSize.min, children: [
            if (_fin == null) ...[
              const _EnDirecto(),
              const SizedBox(width: 10),
            ],
            Text('Espacio', style: zTitle(20)),
          ]),
          actions: [
            if (_fin == null && _soyAnfitrion)
              TextButton(
                onPressed: _salir,
                child: const Text('Terminar', style: TextStyle(color: ZColors.rojo, fontSize: 16)),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: _cuerpo(),
      ),
    );
  }

  Widget _cuerpo() {
    if (_fin != null) {
      return _Mensaje(
        icono: Icons.podcasts,
        texto: _fin!,
        boton: 'Volver',
        onPressed: () => Navigator.of(context).pop(),
      );
    }
    if (_error != null) {
      return _Mensaje(icono: Icons.error_outline, texto: _error!, boton: 'Reintentar', onPressed: _conectar);
    }
    final e = _e;
    final room = _room;
    if (_conectando || e == null || room == null) {
      return const Center(child: CircularProgressIndicator());
    }

    // Quién está conectado ahora mismo (LiveKit).
    final conectados = <String, Participant>{
      for (final p in room.remoteParticipants.values) p.identity: p,
      if (room.localParticipant case final yo?) yo.identity: yo,
    };
    final voces = [e.anfitrionId, ...e.ponentes];
    final oyentes = conectados.values.where((p) => !voces.contains(p.identity)).toList();

    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 20), children: [
          Text(e.titulo, style: zTitle(24)),
          const SizedBox(height: 6),
          Text(
            'Con @${e.anfitrionHandle} · ${oyentes.length == 1 ? '1 oyente' : '${oyentes.length} oyentes'}',
            style: TextStyle(color: ZColors.gris),
          ),
          if (e.anfitrionFuera && !_soyAnfitrion) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: ZColors.crema, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Icon(Icons.wifi_off, color: ZColors.gris),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('El anfitrión se ha desconectado. Si no vuelve en 5 minutos, '
                      'el Espacio se cerrará.'),
                ),
              ]),
            ),
          ],
          if (!room.canPlaybackAudio) ...[
            const SizedBox(height: 16),
            // Los navegadores no reproducen audio hasta que se toca algo.
            FilledButton.icon(
              onPressed: () => room.startAudio().then((_) => _refrescar()),
              icon: const Icon(Icons.volume_up),
              label: const Text('Toca para escuchar'),
            ),
          ],
          const SizedBox(height: 24),
          _Titulo('Hablan', '${voces.length}/${EspaciosService.maxPonentes + 1}'),
          const SizedBox(height: 12),
          Wrap(spacing: 18, runSpacing: 16, children: [
            for (final uid in voces)
              _Persona(
                uid: uid,
                participante: conectados[uid],
                etiqueta: uid == e.anfitrionId ? 'Anfitrión' : 'Ponente',
                onTap: _soyAnfitrion && uid != _uid ? () => _opcionesPonente(e, uid) : null,
              ),
          ]),
          if (_soyAnfitrion && e.manos.isNotEmpty) ...[
            const SizedBox(height: 28),
            _Titulo('Piden la palabra', '${e.manos.length}'),
            const SizedBox(height: 4),
            for (final uid in e.manos) _Peticion(espacio: e, uid: uid, ocupado: _ocupado, hacer: _hacer),
          ],
          const SizedBox(height: 28),
          _Titulo('Escuchan', '${oyentes.length}/${EspaciosService.maxOyentes}'),
          const SizedBox(height: 12),
          if (oyentes.isEmpty)
            Text('Todavía no hay oyentes', style: TextStyle(color: ZColors.gris))
          else
            Wrap(spacing: 14, runSpacing: 14, children: [
              for (final p in oyentes)
                _Persona(
                  uid: p.identity,
                  participante: p,
                  pequena: true,
                  mano: e.manos.contains(p.identity),
                  onTap: _soyAnfitrion && p.identity != _uid ? () => _opcionesOyente(e, p.identity) : null,
                ),
            ]),
        ]),
      ),
      const Divider(height: 1),
      SafeArea(top: false, child: _barraInferior(e)),
    ]);
  }

  Widget _barraInferior(Espacio e) {
    final mano = e.manos.contains(_uid);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(children: [
        if (_puedoHablar) ...[
          IconButton.filled(
            tooltip: _micro ? 'Silenciar mi micro' : 'Activar mi micro',
            iconSize: 28,
            style: IconButton.styleFrom(
              backgroundColor: _micro ? ZColors.rojo : ZColors.crema,
              foregroundColor: _micro ? Colors.white : ZColors.tinta,
              minimumSize: const Size(56, 56),
            ),
            onPressed: () => _ponerMicro(!_micro),
            icon: Icon(_micro ? Icons.mic : Icons.mic_off),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(_micro ? 'Te están escuchando' : 'Tienes el micro apagado',
                style: TextStyle(color: ZColors.gris)),
          ),
          if (!_soyAnfitrion)
            OutlinedButton(
              onPressed: _ocupado ? null : () => _hacer(() => _service.dejarPalabra(_id)),
              child: const Text('Dejar la palabra'),
            ),
        ] else ...[
          Expanded(
            child: FilledButton.icon(
              style: mano
                  ? FilledButton.styleFrom(backgroundColor: ZColors.crema, foregroundColor: ZColors.tinta)
                  : null,
              onPressed: _ocupado
                  ? null
                  : () => _hacer(() => mano ? _service.bajarMano(_id) : _service.levantarMano(_id)),
              icon: const Text('✋', style: TextStyle(fontSize: 20)),
              label: Text(mano ? 'Bajar la mano' : 'Levantar la mano'),
            ),
          ),
        ],
      ]),
    );
  }

  Future<void> _opcionesPonente(Espacio e, String uid) async {
    final accion = await _menu([
      ('silenciar', Icons.mic_off_outlined, 'Silenciar'),
      ('quitar', Icons.voice_over_off_outlined, 'Quitar la palabra'),
      ('expulsar', Icons.block, 'Sacar del Espacio'),
    ]);
    switch (accion) {
      case 'silenciar':
        await _hacer(() => _service.silenciar(_id, uid));
      case 'quitar':
        await _hacer(() => _service.quitarPalabra(_id, uid));
      case 'expulsar':
        await _hacer(() => _service.expulsar(_id, uid));
    }
  }

  Future<void> _opcionesOyente(Espacio e, String uid) async {
    final lleno = e.ponentes.length >= EspaciosService.maxPonentes;
    final accion = await _menu([
      if (!lleno) ('dar', Icons.record_voice_over_outlined, 'Dar la palabra'),
      ('expulsar', Icons.block, 'Sacar del Espacio'),
    ]);
    switch (accion) {
      case 'dar':
        await _hacer(() => _service.darPalabra(_id, uid));
      case 'expulsar':
        await _hacer(() => _service.expulsar(_id, uid));
    }
  }

  Future<String?> _menu(List<(String, IconData, String)> opciones) => showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (valor, icono, texto) in opciones)
              ListTile(
                leading: Icon(icono, color: valor == 'expulsar' ? ZColors.rojo : null),
                title: Text(texto, style: valor == 'expulsar' ? const TextStyle(color: ZColors.rojo) : null),
                onTap: () => Navigator.pop(ctx, valor),
              ),
          ]),
        ),
      );
}

/// Pastilla roja «EN DIRECTO».
class _EnDirecto extends StatelessWidget {
  const _EnDirecto();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: ZColors.rojo, borderRadius: BorderRadius.circular(6)),
        child: const Text('EN DIRECTO',
            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
      );
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto, this.cuenta);
  final String texto;
  final String cuenta;

  @override
  Widget build(BuildContext context) => Row(children: [
        Text(texto, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(width: 8),
        Text(cuenta, style: TextStyle(color: ZColors.gris)),
      ]);
}

/// Avatar de alguien en la sala: aro rojo mientras habla, micro tachado si está en silencio.
class _Persona extends StatelessWidget {
  const _Persona({
    required this.uid,
    required this.participante,
    this.etiqueta,
    this.pequena = false,
    this.mano = false,
    this.onTap,
  });
  final String uid;
  final Participant? participante;
  final String? etiqueta;
  final bool pequena;
  final bool mano;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = participante;
    final radio = pequena ? 22.0 : 32.0;
    return StreamBuilder<Map<String, dynamic>?>(
      stream: ZurdoService.instance.user(uid),
      builder: (context, snap) {
        final u = snap.data;
        final nombre = u?['name'] as String? ?? p?.name ?? '';
        final handle = u?['handle'] as String? ?? _handleDe(p) ?? '';
        final hablando = p?.isSpeaking ?? false;
        final silencio = !pequena && (p == null || p.isMuted);
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: pequena ? 64 : 84,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Stack(clipBehavior: Clip.none, children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: hablando ? ZColors.rojo : Colors.transparent, width: 3),
                  ),
                  child: Avatar(
                      name: nombre, handle: handle, radius: radio, photoUrl: u?['photoUrl'] as String?),
                ),
                if (silencio)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: CircleAvatar(
                      radius: 11,
                      backgroundColor: ZColors.fondo,
                      child: Icon(Icons.mic_off, size: 14, color: ZColors.gris),
                    ),
                  ),
                if (mano) const Positioned(right: -2, top: -4, child: Text('✋', style: TextStyle(fontSize: 18))),
                if (p == null && !pequena)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: ZColors.fondo.withValues(alpha: 0.5)),
                    ),
                  ),
              ]),
              const SizedBox(height: 4),
              Text(nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: pequena ? 12 : 13, fontWeight: FontWeight.w600)),
              if (etiqueta != null)
                Text(etiqueta!, style: TextStyle(fontSize: 11, color: ZColors.gris)),
            ]),
          ),
        );
      },
    );
  }

  static String? _handleDe(Participant? p) {
    try {
      final m = jsonDecode(p?.metadata ?? '');
      return m is Map ? m['handle'] as String? : null;
    } catch (_) {
      return null;
    }
  }
}

/// Fila de quien pide la palabra (solo la ve el anfitrión).
class _Peticion extends StatelessWidget {
  const _Peticion({required this.espacio, required this.uid, required this.ocupado, required this.hacer});
  final Espacio espacio;
  final String uid;
  final bool ocupado;
  final Future<void> Function(Future<void> Function()) hacer;

  @override
  Widget build(BuildContext context) {
    final service = EspaciosService.instance;
    final lleno = espacio.ponentes.length >= EspaciosService.maxPonentes;
    return StreamBuilder<Map<String, dynamic>?>(
      stream: ZurdoService.instance.user(uid),
      builder: (context, snap) {
        final u = snap.data;
        final nombre = u?['name'] as String? ?? '';
        final handle = u?['handle'] as String? ?? '';
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Avatar(name: nombre, handle: handle, radius: 20, photoUrl: u?['photoUrl'] as String?),
          title: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(handle.isEmpty ? '' : '@$handle'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              tooltip: 'Rechazar',
              onPressed: ocupado ? null : () => hacer(() => service.rechazarMano(espacio.id, uid)),
              icon: Icon(Icons.close, color: ZColors.gris),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
              onPressed: ocupado || lleno ? null : () => hacer(() => service.darPalabra(espacio.id, uid)),
              child: Text(lleno ? 'Lleno' : 'Dar la palabra'),
            ),
          ]),
        );
      },
    );
  }
}

class _Mensaje extends StatelessWidget {
  const _Mensaje({required this.icono, required this.texto, required this.boton, required this.onPressed});
  final IconData icono;
  final String texto;
  final String boton;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, size: 56, color: ZColors.morado),
            const SizedBox(height: 16),
            Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(160, 44)),
              onPressed: onPressed,
              child: Text(boton),
            ),
          ]),
        ),
      );
}
