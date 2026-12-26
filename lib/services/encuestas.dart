import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../models/post.dart';
import 'zurdo_service.dart';

/// Lo que se sabe de una encuesta: [votos] es null mientras no se pueda enseñar.
typedef EstadoEncuesta = ({int? miVoto, List<int>? votos, bool terminada});

/// Votar y ver resultados. El voto lo guarda y lo cuenta la Cloud Function
/// votarEncuesta; aquí solo se lee el voto propio y el recuento.
///
/// Para gastar pocas lecturas, lo ya leído se recuerda mientras la app está abierta: el
/// voto no cambia nunca y el recuento de una encuesta terminada tampoco.
class EncuestasService {
  EncuestasService._();
  static final instance = EncuestasService._();

  static const _refresco = Duration(minutes: 1);

  final _db = FirebaseFirestore.instance;
  final _functions = FirebaseFunctions.instanceFor(region: 'europe-southwest1');

  String? _uid;
  final _miVoto = <String, int?>{};
  final _recuentos = <String, ({List<int> votos, DateTime leido})>{};

  /// El servidor dijo que han terminado (por si el reloj del móvil va atrasado).
  final _cerradas = <String>{};

  /// Al entrar con otra cuenta, no vale lo recordado de la anterior.
  void _miCuenta() {
    final uid = ZurdoService.instance.uid;
    if (_uid == uid) return;
    _uid = uid;
    _miVoto.clear();
    _recuentos.clear();
  }

  DocumentReference<Map<String, dynamic>> _post(String id) => _db.collection('posts').doc(id);

  Future<EstadoEncuesta> estado(Post post) async {
    _miCuenta();
    final id = post.id;
    final terminada = post.encuesta!.terminada || _cerradas.contains(id);
    if (!_miVoto.containsKey(id)) {
      final ref = _post(id).collection('votos').doc(_uid);
      var opcion = await _voto(ref, Source.cache);
      // Terminada: los resultados se ven sin gastar una lectura en saber qué voté.
      if (opcion == null && !terminada) opcion = await _voto(ref, Source.server);
      if (opcion != null || !terminada) _miVoto[id] = opcion;
    }
    final miVoto = _miVoto[id];
    final visible = terminada || miVoto != null;
    return (miVoto: miVoto, votos: visible ? await _recuento(post, terminada) : null, terminada: terminada);
  }

  Future<int?> _voto(DocumentReference<Map<String, dynamic>> ref, Source de) async {
    try {
      return ((await ref.get(GetOptions(source: de))).data()?['opcion'] as num?)?.toInt();
    } on FirebaseException {
      if (de == Source.cache) return null; // No está en la caché.
      rethrow;
    }
  }

  Future<List<int>> _recuento(Post post, bool terminada) async {
    final ya = _recuentos[post.id];
    if (ya != null) {
      final definitivo = terminada && ya.leido.isAfter(post.encuesta!.termina);
      if (definitivo || DateTime.now().difference(ya.leido) < _refresco) return ya.votos;
    }
    final d = (await _post(post.id).collection('encuesta').doc('resultado').get()).data();
    // Sin documento: todavía no ha votado nadie.
    return _guardar(post, d?['votos'] as List?);
  }

  List<int> _guardar(Post post, List? crudos) {
    final n = post.encuesta!.opciones.length;
    final votos = [for (var i = 0; i < n; i++) crudos != null && i < crudos.length ? (crudos[i] as num).toInt() : 0];
    _recuentos[post.id] = (votos: votos, leido: DateTime.now());
    return votos;
  }

  /// Vota. No se puede cambiar después.
  Future<EstadoEncuesta> votar(Post post, int opcion) async {
    _miCuenta();
    try {
      final r = await _functions
          .httpsCallable('votarEncuesta')
          .call<Map<String, dynamic>>({'postId': post.id, 'opcion': opcion});
      _miVoto[post.id] = opcion;
      return (miVoto: opcion, votos: _guardar(post, r.data['votos'] as List?), terminada: false);
    } on FirebaseFunctionsException catch (e) {
      debugPrint('votarEncuesta: ${e.code} ${e.message}');
      switch (e.code) {
        case 'already-exists': // Votó desde otro dispositivo.
          _miVoto.remove(post.id);
        case 'deadline-exceeded' when e.message == _terminada:
          _cerradas.add(post.id);
        case 'permission-denied' || 'not-found' || 'unauthenticated':
          break;
        default:
          throw ZurdoException('No se pudo votar. Inténtalo de nuevo');
      }
      throw ZurdoException(e.message ?? 'No se pudo votar');
    }
  }

  /// Mismo texto que en functions/index.js.
  static const _terminada = 'La encuesta ha terminado';
}
