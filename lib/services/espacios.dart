import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import 'zurdo_service.dart';

/// Un Espacio: audio en directo con anfitrión, ponentes y oyentes (LiveKit).
class Espacio {
  Espacio({
    required this.id,
    required this.titulo,
    required this.anfitrionId,
    required this.anfitrionNombre,
    required this.anfitrionHandle,
    required this.enDirecto,
    required this.ponentes,
    required this.manos,
    required this.expulsados,
    required this.oyentes,
    required this.creadoEn,
    required this.anfitrionFuera,
  });

  factory Espacio.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    List<String> lista(String k) => List<String>.from(m[k] as List? ?? const []);
    return Espacio(
      id: d.id,
      titulo: m['titulo'] as String? ?? '',
      anfitrionId: m['anfitrionId'] as String? ?? '',
      anfitrionNombre: m['anfitrionNombre'] as String? ?? '',
      anfitrionHandle: m['anfitrionHandle'] as String? ?? '',
      enDirecto: m['estado'] == 'directo',
      ponentes: lista('ponentes'),
      manos: lista('manos'),
      expulsados: lista('expulsados'),
      oyentes: (m['oyentes'] as num?)?.toInt() ?? 0,
      creadoEn: (m['creadoEn'] as Timestamp?)?.toDate() ?? DateTime.now(),
      anfitrionFuera: m['anfitrionFueraDesde'] != null,
    );
  }

  final String id;
  final String titulo;
  final String anfitrionId;
  final String anfitrionNombre;
  final String anfitrionHandle;
  final bool enDirecto;

  /// Quienes tienen la palabra (sin contar al anfitrión). Máximo [EspaciosService.maxPonentes].
  final List<String> ponentes;

  /// Quienes han levantado la mano.
  final List<String> manos;
  final List<String> expulsados;
  final int oyentes;
  final DateTime creadoEn;

  /// El anfitrión se ha desconectado: si no vuelve en 5 minutos, el Espacio se cierra.
  final bool anfitrionFuera;

  bool esAnfitrion(String uid) => uid == anfitrionId;
  bool puedeHablar(String uid) => esAnfitrion(uid) || ponentes.contains(uid);
}

/// Error con un mensaje para enseñar tal cual.
class EspacioException implements Exception {
  EspacioException(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

class EspaciosService {
  EspaciosService._();
  static final instance = EspaciosService._();

  // LiveKit Cloud, plan gratuito: 100 conexiones a la vez en todo el proyecto.
  static const maxPonentes = 5;
  static const maxOyentes = 50;
  static const maxTitulo = 80;

  static const lleno = 'Este Espacio está lleno. Inténtalo más tarde.';
  static const noDisponible = 'Los Espacios no están disponibles ahora mismo. Vuelve pronto.';

  /// Traduce un fallo al conectar con LiveKit a un aviso amable.
  static String avisoDeConexion(Object error) {
    final t = '$error'.toLowerCase();
    if (RegExp(r'quota|minutes|billing').hasMatch(t)) return noDisponible;
    if (RegExp(r'full|limit|max.?participants|exceed|429|capacity').hasMatch(t)) return lleno;
    return 'No se pudo entrar en el Espacio. Inténtalo de nuevo.';
  }

  final _db = FirebaseFirestore.instance;
  final _functions = FirebaseFunctions.instanceFor(region: 'europe-southwest1');

  CollectionReference<Map<String, dynamic>> get _espacios => _db.collection('espacios');

  String get _uid => ZurdoService.instance.uid;

  /// Espacios en directo, los más recientes primero.
  Stream<List<Espacio>> enDirecto() => _espacios
      .where('estado', isEqualTo: 'directo')
      .orderBy('creadoEn', descending: true)
      .limit(10)
      .snapshots()
      .map((s) => s.docs.map(Espacio.fromDoc).toList());

  Stream<Espacio?> espacio(String id) =>
      _espacios.doc(id).snapshots().map((d) => d.exists ? Espacio.fromDoc(d) : null);

  Future<T> _llamar<T>(String nombre, Map<String, dynamic> datos) async {
    try {
      final r = await _functions.httpsCallable(nombre).call<Map<String, dynamic>>(datos);
      return r.data as T;
    } on FirebaseFunctionsException catch (e) {
      // El aviso al usuario es genérico; el error real queda en la consola.
      debugPrint('Espacios: $nombre falló [${e.code}] ${e.message} ${e.details ?? ''}');
      throw EspacioException(switch (e.code) {
        'resource-exhausted' when nombre == 'tokenEspacio' => lleno,
        'unavailable' || 'internal' when nombre != 'moderarEspacio' => noDisponible,
        _ => e.message ?? 'No se pudo completar (${e.code})',
      });
    }
  }

  /// Crea un Espacio (cualquier usuario con sesión) y devuelve su id.
  Future<String> crear(String titulo) async {
    final r = await _llamar<Map<String, dynamic>>('crearEspacio', {'titulo': titulo.trim()});
    return r['id'] as String;
  }

  /// Dirección del servidor de LiveKit y token para entrar en la sala.
  Future<({String url, String token})> token(String espacioId) async {
    final r = await _llamar<Map<String, dynamic>>('tokenEspacio', {'espacioId': espacioId});
    return (url: r['url'] as String, token: r['token'] as String);
  }

  Future<void> _moderar(String espacioId, String accion, [String? uid]) =>
      _llamar<Map<String, dynamic>>('moderarEspacio', {
        'espacioId': espacioId,
        'accion': accion,
        if (uid != null) 'uid': uid,
      });

  Future<void> darPalabra(String id, String uid) => _moderar(id, 'darPalabra', uid);
  Future<void> quitarPalabra(String id, String uid) => _moderar(id, 'quitarPalabra', uid);
  Future<void> rechazarMano(String id, String uid) => _moderar(id, 'bajarMano', uid);
  Future<void> silenciar(String id, String uid) => _moderar(id, 'silenciar', uid);
  Future<void> expulsar(String id, String uid) => _moderar(id, 'expulsar', uid);
  Future<void> dejarPalabra(String id) => _moderar(id, 'dejarPalabra');
  Future<void> terminar(String id) => _moderar(id, 'terminar');

  /// Levantar y bajar la mano lo hace el propio oyente (lo permiten las reglas).
  Future<void> levantarMano(String id) =>
      _espacios.doc(id).update({'manos': FieldValue.arrayUnion([_uid])});
  Future<void> bajarMano(String id) =>
      _espacios.doc(id).update({'manos': FieldValue.arrayRemove([_uid])});
}
