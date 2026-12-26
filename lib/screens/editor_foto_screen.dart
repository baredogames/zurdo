import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/edicion_foto.dart';
import '../services/foto_editada.dart';
import '../theme.dart';

/// Abre el editor de fotos. Devuelve la foto editada en JPG, o null si no se cambió nada.
Future<Uint8List?> editarFoto(BuildContext context, Uint8List original) => Navigator.of(context).push<Uint8List>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => EditorFotoScreen(original: original)));

enum _Herramienta { texto, dibujar, recortar }

/// Editor sencillo: texto, dibujo a mano alzada, recorte y deshacer. Siempre sobre
/// negro, como el visor de fotos: se ve igual en tema claro y oscuro.
class EditorFotoScreen extends StatefulWidget {
  const EditorFotoScreen({super.key, required this.original});
  final Uint8List original;

  @override
  State<EditorFotoScreen> createState() => _EditorFotoScreenState();
}

class _EditorFotoScreenState extends State<EditorFotoScreen> {
  static const _colores = <(Color, String)>[
    (Colors.white, 'Blanco'),
    (Color(0xFF141413), 'Negro'),
    (ZColors.rojo, 'Rojo'),
    (ZColors.amarillo, 'Amarillo'),
    (ZColors.moradoClaro, 'Morado'),
    (Color(0xFF1E88E5), 'Azul'),
    (Color(0xFF2E9E5B), 'Verde'),
  ];

  ui.Image? _foto;
  EdicionFoto? _ed;
  Object? _error;
  bool _exportando = false;

  var _herramienta = _Herramienta.texto;
  Color _color = Colors.white;

  /// Tamaños en proporción al lado mayor de lo que se ve.
  double _tamTexto = 0.08;
  double _grosor = 0.012;

  int? _elegido;

  /// Recorte que se está ajustando, todavía sin aplicar.
  Rect? _recorte;

  // Gesto en curso (un solo dedo).
  int? _dedo;
  late Offset _inicio;
  bool _movido = false;
  TextoFoto? _tocado;
  Rect? _recorteInicio;
  var _bordes = (izq: false, der: false, arr: false, aba: false);

  @override
  void initState() {
    super.initState();
    _abrir();
  }

  Future<void> _abrir() async {
    try {
      final foto = await abrirFoto(widget.original);
      if (!mounted) return foto.dispose();
      setState(() {
        _foto = foto;
        _ed = EdicionFoto(Size(foto.width.toDouble(), foto.height.toDouble()))..addListener(_repintar);
      });
    } catch (e) {
      debugPrint('Editor de fotos: $e');
      if (mounted) setState(() => _error = e);
    }
  }

  void _repintar() => setState(() {});

  @override
  void dispose() {
    _ed?.dispose();
    _foto?.dispose();
    super.dispose();
  }

  double get _lado => _ed!.actual.recorte.longestSide;
  bool get _recortando => _herramienta == _Herramienta.recortar;
  bool get _hayCambios => _ed != null && (_ed!.cambiada || (_recorte != null && _recorte != _ed!.actual.recorte));

  void _elegirHerramienta(_Herramienta h) {
    _aplicarRecorte();
    setState(() {
      _herramienta = h;
      _elegido = null;
      _recorte = h == _Herramienta.recortar ? _ed!.actual.recorte : null;
    });
  }

  void _aplicarRecorte() {
    final r = _recorte;
    if (r != null) _ed!.recortar(r);
  }

  void _deshacer() {
    final ed = _ed!;
    // Un recorte a medio ajustar es lo último que se hizo: se descarta primero.
    if (_recorte == null || _recorte == ed.actual.recorte) ed.deshacer();
    setState(() {
      if (_recortando) _recorte = ed.actual.recorte;
      if (ed.texto(_elegido) == null) _elegido = null;
    });
  }

  Future<void> _listo() async {
    _aplicarRecorte();
    if (!_ed!.cambiada) return Navigator.of(context).pop();
    setState(() => _exportando = true);
    // Un fotograma, para que se vea el indicador antes de comprimir (en la web
    // la compresión va en el mismo hilo que la pantalla).
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      final jpg = await exportarFoto(_foto!, _ed!.actual);
      if (mounted) Navigator.of(context).pop(jpg);
    } catch (e) {
      debugPrint('Exportar foto: $e');
      if (!mounted) return;
      setState(() => _exportando = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No se pudo guardar la foto. Inténtalo de nuevo')));
    }
  }

  Future<void> _confirmarSalir() async {
    final salir = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Descartar los cambios?'),
        content: const Text('La foto se quedará como estaba.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir editando')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Descartar', style: TextStyle(color: ZColors.rojo)),
          ),
        ],
      ),
    );
    if (salir == true && mounted) Navigator.of(context).pop();
  }

  // ---------- Texto ----------

  Future<String?> _pedirTexto(String inicial) => showDialog<String>(
        context: context,
        builder: (_) => _DialogoTexto(inicial: inicial),
      );

  Future<void> _nuevoTexto(Offset centro) async {
    final t = (await _pedirTexto(''))?.trim() ?? '';
    if (t.isEmpty || !mounted) return;
    final id = _ed!.ponerTexto(t, centro: centro, color: _color, tam: _tamTexto * _lado);
    setState(() => _elegido = id);
  }

  Future<void> _cambiarTexto(TextoFoto actual) async {
    final t = (await _pedirTexto(actual.texto))?.trim();
    if (t == null || t == actual.texto || !mounted) return;
    if (t.isEmpty) {
      setState(() => _elegido = null);
      _ed!.quitarTexto(actual.id);
    } else {
      _ed!.cambiarTexto(actual.id, texto: t);
    }
  }

  void _elegirColor(Color c) {
    setState(() => _color = c);
    final t = _ed!.texto(_elegido);
    if (t != null && t.color != c) _ed!.cambiarTexto(t.id, color: c);
  }

  // ---------- Gestos ----------

  void _baja(PointerDownEvent e, _Vista v) {
    if (_dedo != null || _exportando) return;
    _dedo = e.pointer;
    _inicio = e.localPosition;
    _movido = false;
    final p = v.aFoto(e.localPosition);
    switch (_herramienta) {
      case _Herramienta.dibujar:
        _ed!.empezarTrazo(p, color: _color, grosor: _grosor * _lado);
      case _Herramienta.texto:
        // El de encima primero; con margen para que los textos pequeños se puedan coger.
        final margen = 12 / v.escala;
        _tocado = null;
        for (final c in _ed!.actual.capas.reversed) {
          if (c is TextoFoto && zonaDeTexto(c, _ed!.tamano).inflate(margen).contains(p)) {
            _tocado = c;
            break;
          }
        }
        setState(() {
          _elegido = _tocado?.id;
          if (_tocado case final t?) _color = t.color;
        });
      case _Herramienta.recortar:
        final r = _recorteInicio = _recorte!;
        final d = 28 / v.escala;
        final enAlto = p.dy > r.top - d && p.dy < r.bottom + d;
        final enAncho = p.dx > r.left - d && p.dx < r.right + d;
        // En recortes pequeños, el borde más cercano manda.
        final izq = enAlto && (p.dx - r.left).abs() < d && (p.dx - r.left).abs() <= (p.dx - r.right).abs();
        final arr = enAncho && (p.dy - r.top).abs() < d && (p.dy - r.top).abs() <= (p.dy - r.bottom).abs();
        _bordes = (
          izq: izq,
          der: !izq && enAlto && (p.dx - r.right).abs() < d,
          arr: arr,
          aba: !arr && enAncho && (p.dy - r.bottom).abs() < d,
        );
        if (!enAlto || !enAncho) _recorteInicio = null;
    }
  }

  void _mueve(PointerMoveEvent e, _Vista v) {
    if (e.pointer != _dedo) return;
    final p = v.aFoto(e.localPosition);
    if (_herramienta == _Herramienta.dibujar) return _ed!.seguirTrazo(p);
    final primero = !_movido;
    if (primero && (e.localPosition - _inicio).distance < 6) return;
    _movido = true;
    final delta = (e.localPosition - _inicio) / v.escala;
    if (_tocado case final t? when _herramienta == _Herramienta.texto) {
      _ed!.cambiarTexto(t.id, centro: t.centro + delta, mismoPaso: !primero);
    } else if (_recorteInicio case final r? when _recortando) {
      setState(() => _recorte = _ajustar(r, delta));
    }
  }

  /// Mueve el recorte entero o los bordes que se cogieron, sin salirse de la foto.
  Rect _ajustar(Rect r, Offset d) {
    final foto = _ed!.tamano;
    final b = _bordes;
    if (!b.izq && !b.der && !b.arr && !b.aba) {
      return r.shift(Offset(
        d.dx.clamp(-r.left, math.max(-r.left, foto.width - r.right)),
        d.dy.clamp(-r.top, math.max(-r.top, foto.height - r.bottom)),
      ));
    }
    final minAncho = math.min(foto.width * 0.1, r.width);
    final minAlto = math.min(foto.height * 0.1, r.height);
    return Rect.fromLTRB(
      b.izq ? (r.left + d.dx).clamp(0.0, r.right - minAncho) : r.left,
      b.arr ? (r.top + d.dy).clamp(0.0, r.bottom - minAlto) : r.top,
      b.der ? (r.right + d.dx).clamp(r.left + minAncho, foto.width) : r.right,
      b.aba ? (r.bottom + d.dy).clamp(r.top + minAlto, foto.height) : r.bottom,
    );
  }

  void _sube(PointerUpEvent e, _Vista v) {
    if (e.pointer != _dedo) return;
    _dedo = null;
    if (_herramienta != _Herramienta.texto || _movido) return;
    final p = v.aFoto(e.localPosition);
    if (_tocado case final t?) {
      _cambiarTexto(t);
    } else if (_ed!.actual.recorte.contains(p)) {
      _nuevoTexto(p);
    }
  }

  // ---------- Pantalla ----------

  @override
  Widget build(BuildContext context) {
    final lista = _ed != null && !_exportando;
    return PopScope(
      canPop: !_hayCambios && !_exportando,
      onPopInvokedWithResult: (salio, _) {
        if (!salio && !_exportando) _confirmarSalir();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        // Al escribir, el teclado no encoge la foto.
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            tooltip: 'Cancelar',
            icon: const Icon(Icons.close),
            onPressed: _exportando ? null : () => Navigator.of(context).maybePop(),
          ),
          actions: [
            IconButton(
              tooltip: 'Deshacer',
              icon: const Icon(Icons.undo),
              disabledColor: Colors.white30,
              onPressed: lista && _hayCambios ? _deshacer : null,
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(80, 40), disabledBackgroundColor: Colors.white24),
                onPressed: lista ? _listo : null,
                child: _exportando
                    ? const SizedBox(
                        width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Listo'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _error != null
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No se pudo abrir esta foto para editarla.',
                        textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
                  ),
                )
              : _ed == null
                  ? const Center(child: CircularProgressIndicator())
                  : Column(children: [
                      Expanded(child: _lienzo()),
                      _opciones(),
                      _barra(),
                    ]),
        ),
      ),
    );
  }

  Widget _lienzo() => LayoutBuilder(builder: (context, c) {
        // Al recortar se ve la foto entera, para poder recuperar lo ya recortado.
        final visible = _recortando ? Offset.zero & _ed!.tamano : _ed!.actual.recorte;
        final v = _Vista(visible, c.biggest);
        return Listener(
          key: const ValueKey('lienzo'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _baja(e, v),
          onPointerMove: (e) => _mueve(e, v),
          onPointerUp: (e) => _sube(e, v),
          onPointerCancel: (e) {
            if (e.pointer == _dedo) _dedo = null;
          },
          child: CustomPaint(
            size: Size.infinite,
            painter: _Pintor(
              foto: _foto!,
              estado: _ed!.actual,
              vista: v,
              recorte: _recorte,
              elegido: _ed!.texto(_elegido),
            ),
          ),
        );
      });

  Widget _opciones() {
    const ayuda = TextStyle(color: Colors.white70, fontSize: 13);
    if (_recortando) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 104),
        child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          const Text('Arrastra los bordes o las esquinas', textAlign: TextAlign.center, style: ayuda),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton(
              onPressed: () => setState(() => _recorte = Offset.zero & _ed!.tamano),
              child: const Text('Foto entera', style: TextStyle(color: Colors.white)),
            ),
            const SizedBox(width: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(96, 40), backgroundColor: Colors.white, foregroundColor: Colors.black),
              onPressed: () => _elegirHerramienta(_Herramienta.texto),
              child: const Text('Recortar'),
            ),
          ]),
        ]),
      );
    }
    final deTexto = _herramienta == _Herramienta.texto;
    final t = deTexto ? _ed!.texto(_elegido) : null;
    final (min, max) = deTexto ? (0.03, 0.25) : (0.004, 0.05);
    final valor = (t != null ? t.tam / _lado : (deTexto ? _tamTexto : _grosor)).clamp(min, max);
    return ConstrainedBox(
      // Mínimo y no fijo: con letra grande en el sistema, la ayuda ocupa más líneas.
      constraints: const BoxConstraints(minHeight: 104),
      child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        if (deTexto)
          const Text('Toca la foto para escribir y arrastra el texto para moverlo', textAlign: TextAlign.center, style: ayuda)
        else
          const Text('Dibuja con el dedo sobre la foto', textAlign: TextAlign.center, style: ayuda),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final (c, nombre) in _colores)
            Semantics(
              button: true,
              selected: _color == c,
              label: 'Color $nombre',
              child: InkResponse(
                radius: 22,
                onTap: () => _elegirColor(c),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: _color == c ? Colors.white : Colors.white38, width: _color == c ? 4 : 1),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        SizedBox(
          height: 40,
          child: Row(children: [
            const SizedBox(width: 20),
            Icon(deTexto ? Icons.text_fields : Icons.line_weight, color: Colors.white70, size: 20),
            Expanded(
              child: Slider(
                min: min,
                max: max,
                value: valor,
                label: 'Tamaño',
                activeColor: Colors.white,
                inactiveColor: Colors.white24,
                onChangeStart: (_) {
                  // Abre un paso nuevo: todo el movimiento se deshace de una vez.
                  if (t != null) _ed!.cambiarTexto(t.id, tam: t.tam);
                },
                onChanged: (x) {
                  setState(() => deTexto ? _tamTexto = x : _grosor = x);
                  if (t != null) _ed!.cambiarTexto(t.id, tam: x * _lado, mismoPaso: true);
                },
              ),
            ),
            const SizedBox(width: 12),
          ]),
        ),
      ]),
    );
  }

  Widget _barra() {
    Widget boton(_Herramienta h, IconData icono, String texto) {
      final activa = _herramienta == h;
      return Expanded(
        child: Semantics(
          selected: activa,
          child: TextButton(
            onPressed: _exportando ? null : () => _elegirHerramienta(h),
            style: TextButton.styleFrom(
                foregroundColor: activa ? ZColors.amarillo : Colors.white,
                shape: const RoundedRectangleBorder(),
                minimumSize: const Size(48, 56)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icono, size: 22),
              Text(texto, style: const TextStyle(fontSize: 12)),
            ]),
          ),
        ),
      );
    }

    return Row(children: [
      boton(_Herramienta.texto, Icons.title, 'Texto'),
      boton(_Herramienta.dibujar, Icons.brush_outlined, 'Dibujar'),
      boton(_Herramienta.recortar, Icons.crop, 'Recortar'),
    ]);
  }
}

/// Cómo se coloca la parte visible de la foto en la pantalla.
class _Vista {
  _Vista(this.visible, Size hueco) {
    const margen = 20.0; // Para poder coger las esquinas del recorte.
    final ancho = math.max(1.0, hueco.width - margen * 2);
    final alto = math.max(1.0, hueco.height - margen * 2);
    escala = math.min(ancho / visible.width, alto / visible.height);
    origen = Offset(
      (hueco.width - visible.width * escala) / 2,
      (hueco.height - visible.height * escala) / 2,
    );
  }

  final Rect visible;
  late final double escala;
  late final Offset origen;

  Offset aFoto(Offset p) => (p - origen) / escala + visible.topLeft;
}

class _Pintor extends CustomPainter {
  _Pintor({required this.foto, required this.estado, required this.vista, this.recorte, this.elegido});
  final ui.Image foto;
  final EstadoFoto estado;
  final _Vista vista;
  final Rect? recorte;
  final TextoFoto? elegido;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(vista.origen.dx, vista.origen.dy);
    canvas.scale(vista.escala);
    canvas.translate(-vista.visible.left, -vista.visible.top);
    canvas.clipRect(vista.visible);
    pintarFoto(canvas, foto, estado.capas);

    final linea = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / vista.escala;
    if (elegido case final t?) {
      final marco = zonaDeTexto(t, Size(foto.width.toDouble(), foto.height.toDouble())).inflate(6 / vista.escala);
      canvas.drawRect(marco, linea);
    }
    canvas.restore();

    if (recorte case final r?) {
      Offset aPantalla(Offset p) => (p - vista.visible.topLeft) * vista.escala + vista.origen;
      final marco = Rect.fromPoints(aPantalla(r.topLeft), aPantalla(r.bottomRight));
      final entera = Rect.fromPoints(aPantalla(vista.visible.topLeft), aPantalla(vista.visible.bottomRight));
      canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(entera), Path()..addRect(marco)),
        Paint()..color = Colors.black.withValues(alpha: 0.6),
      );
      canvas.drawRect(marco, linea..strokeWidth = 1.5);
      final tirador = Paint()..color = Colors.white;
      for (final p in [marco.topLeft, marco.topRight, marco.bottomLeft, marco.bottomRight]) {
        canvas.drawCircle(p, 8, tirador);
      }
    }
  }

  // La lista de puntos del trazo en curso crece sin cambiar de objeto.
  @override
  bool shouldRepaint(_Pintor old) => true;
}

class _DialogoTexto extends StatefulWidget {
  const _DialogoTexto({required this.inicial});
  final String inicial;

  @override
  State<_DialogoTexto> createState() => _DialogoTextoState();
}

class _DialogoTextoState extends State<_DialogoTexto> {
  late final _texto = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.inicial.isEmpty ? 'Escribir en la foto' : 'Cambiar el texto'),
        content: TextField(
          controller: _texto,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
        ),
        actions: [
          if (widget.inicial.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Quitar', style: TextStyle(color: ZColors.rojo)),
            ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, _texto.text), child: const Text('Aceptar')),
        ],
      );
}
