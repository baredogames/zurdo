import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Lo que se pone encima de una foto. Las medidas van en píxeles de la foto
/// original, así que no dependen del tamaño de la pantalla ni del recorte.
sealed class CapaFoto {
  const CapaFoto();
}

/// Un trazo a mano alzada.
class Trazo extends CapaFoto {
  Trazo({required this.puntos, required this.color, required this.grosor});

  /// Solo crece mientras se dibuja; al levantar el dedo ya no cambia.
  final List<Offset> puntos;
  final Color color;
  final double grosor;
}

/// Un texto colocado sobre la foto; [centro] es su punto medio.
class TextoFoto extends CapaFoto {
  const TextoFoto({
    required this.id,
    required this.texto,
    required this.centro,
    required this.color,
    required this.tam,
  });

  final int id;
  final String texto;
  final Offset centro;
  final Color color;
  final double tam;

  TextoFoto con({String? texto, Offset? centro, Color? color, double? tam}) => TextoFoto(
        id: id,
        texto: texto ?? this.texto,
        centro: centro ?? this.centro,
        color: color ?? this.color,
        tam: tam ?? this.tam,
      );
}

class EstadoFoto {
  const EstadoFoto({required this.recorte, this.capas = const []});

  /// Parte de la foto original que se ve.
  final Rect recorte;
  final List<CapaFoto> capas;
}

/// Cambios hechos a una foto, con «deshacer». Cada paso es un estado completo: la
/// foto original nunca se toca hasta exportarla.
class EdicionFoto extends ChangeNotifier {
  EdicionFoto(this.tamano) : _pasos = [EstadoFoto(recorte: Offset.zero & tamano)];

  final Size tamano;
  final List<EstadoFoto> _pasos;
  int _siguienteId = 0;

  EstadoFoto get actual => _pasos.last;
  bool get cambiada => _pasos.length > 1;

  void _apilar(EstadoFoto e) {
    _pasos.add(e);
    notifyListeners();
  }

  void deshacer() {
    if (!cambiada) return;
    _pasos.removeLast();
    notifyListeners();
  }

  // ---------- Dibujar ----------

  void empezarTrazo(Offset p, {required Color color, required double grosor}) => _apilar(EstadoFoto(
        recorte: actual.recorte,
        capas: [...actual.capas, Trazo(puntos: [p], color: color, grosor: grosor)],
      ));

  void seguirTrazo(Offset p) {
    if (actual.capas.lastOrNull case final Trazo t) {
      t.puntos.add(p);
      notifyListeners();
    }
  }

  // ---------- Texto ----------

  TextoFoto? texto(int? id) {
    for (final c in actual.capas) {
      if (c is TextoFoto && c.id == id) return c;
    }
    return null;
  }

  /// Añade un texto y devuelve su id.
  int ponerTexto(String texto, {required Offset centro, required Color color, required double tam}) {
    final id = _siguienteId++;
    _apilar(EstadoFoto(recorte: actual.recorte, capas: [
      ...actual.capas,
      TextoFoto(id: id, texto: texto, centro: _dentro(centro), color: color, tam: tam),
    ]));
    return id;
  }

  /// Cambia un texto. Con [mismoPaso] se suma al último paso (arrastrar o mover el
  /// deslizador cuenta como un solo «deshacer»).
  void cambiarTexto(int id, {String? texto, Offset? centro, Color? color, double? tam, bool mismoPaso = false}) {
    final nuevo = EstadoFoto(recorte: actual.recorte, capas: [
      for (final c in actual.capas)
        if (c is TextoFoto && c.id == id)
          c.con(texto: texto, centro: centro == null ? null : _dentro(centro), color: color, tam: tam)
        else
          c,
    ]);
    if (mismoPaso && cambiada) _pasos.removeLast();
    _apilar(nuevo);
  }

  void quitarTexto(int id) => _apilar(EstadoFoto(recorte: actual.recorte, capas: [
        for (final c in actual.capas)
          if (c is! TextoFoto || c.id != id) c,
      ]));

  /// Que un texto no se pueda perder fuera de lo que se ve.
  Offset _dentro(Offset p) {
    final r = actual.recorte;
    return Offset(p.dx.clamp(r.left, r.right), p.dy.clamp(r.top, r.bottom));
  }

  // ---------- Recortar ----------

  void recortar(Rect r) {
    final nuevo = r.intersect(Offset.zero & tamano);
    if (nuevo.width < 1 || nuevo.height < 1 || nuevo == actual.recorte) return;
    _apilar(EstadoFoto(recorte: nuevo, capas: actual.capas));
  }
}
