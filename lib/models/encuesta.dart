/// Encuesta de una publicación. Va dentro de la publicación y no cambia nunca; los
/// votos y el recuento los guarda el servidor aparte (posts/{id}/votos y /encuesta).
class Encuesta {
  const Encuesta({required this.opciones, required this.dias, required this.termina});

  static const minOpciones = 2;
  static const maxOpciones = 4;
  static const maxCaracteres = 50;
  static const duraciones = [1, 3, 7];

  final List<String> opciones;
  final int dias;
  final DateTime termina;

  bool get terminada => !DateTime.now().isBefore(termina);

  /// Null si no hay encuesta o no se entiende (así no rompe la publicación).
  static Encuesta? fromMap(Object? raw, DateTime publicada) {
    if (raw is! Map) return null;
    final opciones = raw['opciones'];
    final dias = raw['dias'];
    if (opciones is! List || dias is! num) return null;
    final textos = opciones.whereType<String>().toList();
    if (textos.length < minOpciones || textos.length != opciones.length) return null;
    return Encuesta(
      opciones: textos,
      dias: dias.toInt(),
      termina: publicada.add(Duration(days: dias.toInt())),
    );
  }
}

/// Encuesta que se está escribiendo, antes de publicarla.
class EncuestaNueva {
  const EncuestaNueva({required this.opciones, required this.dias});
  final List<String> opciones;
  final int dias;

  List<String> get _limpias => [for (final o in opciones) o.trim()];

  /// Qué le falta para poder publicarse (null si está bien).
  String? get error {
    final o = _limpias;
    if (o.length < Encuesta.minOpciones || o.length > Encuesta.maxOpciones) return 'Pon de 2 a 4 opciones';
    if (o.any((t) => t.isEmpty)) return 'Rellena todas las opciones';
    if (o.any((t) => t.length > Encuesta.maxCaracteres)) {
      return 'Cada opción puede tener como máximo ${Encuesta.maxCaracteres} caracteres';
    }
    if ({for (final t in o) t.toLowerCase()}.length != o.length) return 'Hay opciones repetidas';
    if (!Encuesta.duraciones.contains(dias)) return 'Elige cuánto dura la encuesta';
    return null;
  }

  Map<String, dynamic> toMap() => {'opciones': _limpias, 'dias': dias};
}

/// Porcentajes enteros que suman 100 (o todos 0 si no hay votos): el redondeo que
/// falta va a las opciones con más decimales.
List<int> porcentajes(List<int> votos) {
  final total = votos.fold(0, (a, b) => a + b);
  if (total == 0) return List.filled(votos.length, 0);
  final r = [for (final v in votos) v * 100 ~/ total];
  final orden = [for (var i = 0; i < votos.length; i++) i]..sort((a, b) {
      final d = (votos[b] * 100 % total).compareTo(votos[a] * 100 % total);
      return d != 0 ? d : a.compareTo(b);
    });
  final faltan = 100 - r.fold<int>(0, (a, b) => a + b);
  for (final i in orden.take(faltan)) {
    r[i]++;
  }
  return r;
}

/// «Quedan 2 días», «Quedan 5 horas»…
String tiempoRestante(DateTime termina, {DateTime? ahora}) {
  final d = termina.difference(ahora ?? DateTime.now());
  if (d <= Duration.zero) return 'Encuesta terminada';
  String n(int v, String uno, String varios) => v == 1 ? 'Queda 1 $uno' : 'Quedan $v $varios';
  if (d.inDays >= 1) return n(d.inDays, 'día', 'días');
  if (d.inHours >= 1) return n(d.inHours, 'hora', 'horas');
  return d.inMinutes < 1 ? 'Queda menos de 1 minuto' : n(d.inMinutes, 'minuto', 'minutos');
}
