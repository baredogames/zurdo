import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../models/chat.dart';
import '../models/comment.dart';
import '../models/encuesta.dart';
import '../models/foto_publicacion.dart';
import '../models/notification.dart';
import '../models/post.dart';
import 'video_local_io.dart' if (dart.library.js_interop) 'video_local_web.dart';

class ZurdoException implements Exception {
  ZurdoException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Las dos listas de un perfil; [coleccion] es su subcolección en users/{id}.
enum ListaPersonas {
  siguiendo('following'),
  seguidores('followers');

  const ListaPersonas(this.coleccion);
  final String coleccion;
}

/// Todo el acceso a Firebase de la app.
class ZurdoService {
  ZurdoService._();
  static final instance = ZurdoService._();

  static const maxChars = 280;

  /// Tope técnico para @zurdo (cuentas oficiales) y cuentas con admin: true.
  static const maxCharsSinLimite = 5000;

  /// Lo que más se puede publicar en un post. Comentarios y respuestas siguen en [maxChars].
  int get maxCharsPublicar => sinLimiteDeCaracteres.value ? maxCharsSinLimite : maxChars;
  static const maxImages = 4;
  static const maxImageBytes = 5 * 1024 * 1024;

  /// Vídeos: uno por publicación, de hasta 60 MB y 1 minuto.
  /// Si cambias el tamaño, cámbialo también en storage.rules.
  static const maxVideoMb = 60;
  static const maxVideoBytes = maxVideoMb * 1024 * 1024;
  static const maxVideoDuration = Duration(seconds: 60);
  static const maxLinkChars = 500;

  final _db = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;
  final _storage = FirebaseStorage.instance;

  String get uid => _auth.currentUser!.uid;
  CollectionReference<Map<String, dynamic>> get _posts => _db.collection('posts');
  CollectionReference<Map<String, dynamic>> get _users => _db.collection('users');

  // ---------- Cuenta ----------

  /// Registro con correo y contraseña. Crea el perfil y manda el correo de verificación.
  Future<void> signUp({
    required String email,
    required String password,
    required String name,
    required String handle,
  }) async {
    _validarPerfil(name, handle);
    registering.value = true;
    try {
      final cred =
          await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
      try {
        await createProfile(name: name, handle: handle);
      } catch (_) {
        // Si el usuario ya existía, deshacemos la cuenta recién creada.
        await cred.user!.delete();
        rethrow;
      }
      try {
        await sendVerificationEmail();
      } catch (_) {
        // Se puede reenviar desde la pantalla de verificación.
      }
    } finally {
      registering.value = false;
    }
  }

  /// true mientras se está creando una cuenta con correo.
  final registering = ValueNotifier<bool>(false);

  Future<void> signIn(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email.trim(), password: password);

  Future<void> signOut() async {
    if (!kIsWeb && _usa('google.com')) {
      try {
        await _googleListo();
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    await _auth.signOut();
  }

  // ---------- Entrar con Google o X ----------

  /// ID del cliente web de OAuth (el oauth_client con client_type 3 de
  /// android/app/google-services.json). En Android hace falta para que Google
  /// devuelva un idToken que Firebase Auth acepte.
  static const googleServerClientId =
      '811949567720-ek7hdmmt9pfq1lm32ktmnorgaouac658.apps.googleusercontent.com';

  Future<void>? _googleInit;
  Future<void> _googleListo() => _googleInit ??= GoogleSignIn.instance
      .initialize(serverClientId: kIsWeb ? null : googleServerClientId)
      .catchError((Object e) {
        _googleInit = null; // Que el siguiente intento vuelva a inicializar.
        throw e;
      });

  /// Pide a Google la credencial (en Android abre el selector de cuentas).
  Future<AuthCredential> _credencialGoogle() async {
    await _googleListo();
    final cuenta = await GoogleSignIn.instance.authenticate();
    final idToken = cuenta.authentication.idToken;
    if (idToken == null) throw ZurdoException('Google no devolvió la credencial');
    return GoogleAuthProvider.credential(idToken: idToken);
  }

  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _auth.signInWithPopup(GoogleAuthProvider());
    } else {
      await _auth.signInWithCredential(await _credencialGoogle());
    }
  }

  Future<void> signInWithX() async {
    final x = TwitterAuthProvider();
    if (kIsWeb) {
      await _auth.signInWithPopup(x);
    } else {
      await _auth.signInWithProvider(x);
    }
  }

  bool _usa(String providerId) =>
      _auth.currentUser?.providerData.any((p) => p.providerId == providerId) ?? false;

  /// true si la cuenta tiene contraseña (y por tanto se confirma con ella).
  bool get usesPassword => _usa('password');

  // ---------- Verificación del correo ----------

  /// Desde esta fecha se exige verificar el correo. Las cuentas anteriores siguen
  /// funcionando igual (solo ven un aviso). Debe coincidir con firestore.rules.
  static final kVerificacionDesde = DateTime.utc(2026, 12, 12, 15); // 16:00 en Madrid

  /// La cuenta tiene que verificar el correo antes de entrar.
  bool needsVerification(User user) {
    if (user.emailVerified) return false;
    final conContrasena = user.providerData.any((p) => p.providerId == 'password');
    if (!conContrasena) return false; // Google y X ya vienen verificados
    final creada = user.metadata.creationTime;
    return creada == null || !creada.isBefore(kVerificacionDesde);
  }

  /// Cuenta antigua con el correo sin verificar: puede entrar, pero le sugerimos verificarlo.
  bool get suggestVerification {
    final u = _auth.currentUser;
    return u != null && usesPassword && !u.emailVerified;
  }

  Future<void> sendVerificationEmail() async {
    await _auth.setLanguageCode('es');
    await _auth.currentUser!.sendEmailVerification();
  }

  /// Vuelve a preguntar a Firebase si ya se pulsó el enlace del correo.
  Future<bool> checkVerified() async {
    final u = _auth.currentUser;
    if (u == null) return false;
    await u.reload();
    final nuevo = _auth.currentUser!;
    // Token nuevo para que las reglas de Firestore vean email_verified = true.
    if (nuevo.emailVerified) await nuevo.getIdToken(true);
    return nuevo.emailVerified;
  }

  Future<void> sendPasswordReset(String email) async {
    await _auth.setLanguageCode('es');
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  // ---------- Perfil ----------

  /// Perfil del usuario actual (null mientras no lo haya creado).
  Stream<DocumentSnapshot<Map<String, dynamic>>> myProfileDoc(String userId) =>
      _users.doc(userId).snapshots(includeMetadataChanges: true);

  void _validarPerfil(String name, String handle) {
    final h = normalizeHandle(handle);
    if (name.trim().isEmpty) throw ZurdoException('Escribe tu nombre');
    if (!RegExp(r'^[a-z0-9_]{3,15}$').hasMatch(h)) {
      throw ZurdoException('El usuario debe tener de 3 a 15 letras, números o _');
    }
  }

  static String normalizeHandle(String handle) =>
      handle.toLowerCase().replaceAll('@', '').trim();

  /// Crea el perfil (nombre y @usuario) del usuario que acaba de entrar.
  /// Sirve para el registro con correo y para quien entra por primera vez con Google o X.
  Future<void> createProfile({required String name, required String handle}) async {
    _validarPerfil(name, handle);
    final h = normalizeHandle(handle);
    final newUid = uid;
    await _db.runTransaction((tx) async {
      final handleRef = _db.collection('handles').doc(h);
      if ((await tx.get(handleRef)).exists) {
        throw ZurdoException('El usuario @$h ya existe');
      }
      tx.set(handleRef, {'uid': newUid});
      tx.set(_users.doc(newUid), {
        'name': name.trim(),
        'handle': h,
        'bio': '',
        'followers': 0,
        'following': 0,
        'createdAt': FieldValue.serverTimestamp(),
        // Constancia de que aceptó normas, privacidad y edad mínima al registrarse.
        'termsAcceptedAt': FieldValue.serverTimestamp(),
        'termsVersion': '2026-12',
      });
    });
    // Todos empiezan siguiendo a las cuentas oficiales, así nadie ve el inicio vacío.
    try {
      for (final id in await _loadOfficialIds()) {
        if (id != newUid) await toggleFollow(id);
      }
    } catch (_) {
      // No es grave: el feed «Siguiendo» incluye igualmente a las cuentas oficiales.
    }
  }

  /// Cuenta de Google o X que entró pero no terminó de crear el perfil: se borra
  /// para no dejar cuentas vacías en Firebase.
  Future<void> cancelIncompleteSignUp() async {
    final u = _auth.currentUser;
    if (u == null) return;
    try {
      await u.delete();
    } catch (_) {
      await signOut();
    }
  }

  // ---------- Sesión: lista de bloqueados siempre a mano ----------

  /// Usuarios que he bloqueado. Las listas de publicaciones los filtran.
  final blocked = ValueNotifier<Set<String>>({});
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _blockedSub;

  /// La cuenta oficial (@zurdo) y las que tienen admin: true (puesto a mano en
  /// la consola) publican sin el límite de caracteres, hasta [maxCharsSinLimite].
  final sinLimiteDeCaracteres = ValueNotifier<bool>(false);

  /// Soy la cuenta oficial @zurdo: puedo dar la insignia de Colaborador.
  final soyZurdo = ValueNotifier<bool>(false);

  /// He elegido en Ajustes que no se vean mis insignias.
  final ocultoInsignias = ValueNotifier<bool>(false);
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _perfilSub;

  /// Publicaciones que he guardado (marcadores). Privado: solo yo lo leo.
  final guardados = ValueNotifier<Set<String>>({});
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _guardadosSub;

  /// Cuentas oficiales de Zurdo (users con official: true, puesto a mano en la consola).
  final officialIds = ValueNotifier<List<String>>(const []);

  void startSession() {
    _blockedSub?.cancel();
    _blockedSub = _users.doc(uid).collection('blocked').snapshots().listen(
        (s) => blocked.value = s.docs.map((d) => d.id).toSet());
    _perfilSub?.cancel();
    _perfilSub = _users.doc(uid).snapshots().listen((d) {
      final u = d.data();
      sinLimiteDeCaracteres.value = u?['admin'] == true || u?['official'] == true;
      soyZurdo.value = u?['official'] == true && u?['handle'] == 'zurdo';
      ocultoInsignias.value = u?['ocultarInsignias'] == true;
    }, onError: (_) {});
    _guardadosSub?.cancel();
    _guardadosSub = _guardadosRef.snapshots().listen(
        (s) => guardados.value = s.docs.map((d) => d.id).toSet(),
        onError: (_) {});
    _refreshOfficialIds();
  }

  Future<void> _refreshOfficialIds() async {
    try {
      officialIds.value = await _loadOfficialIds();
    } catch (_) {
      // Sin conexión: se reintentará en la próxima sesión.
    }
  }

  void endSession() {
    _blockedSub?.cancel();
    _blockedSub = null;
    blocked.value = {};
    _guardadosSub?.cancel();
    _guardadosSub = null;
    guardados.value = {};
    _perfilSub?.cancel();
    _perfilSub = null;
    sinLimiteDeCaracteres.value = false;
    soyZurdo.value = false;
    _perfiles.clear();
    ocultoInsignias.value = false;
    officialIds.value = const [];
  }

  /// Corta un texto largo (p. ej. un post de @zurdo citado) para que quepa en [max].
  static String _recortar(String t, int max) => t.length <= max ? t : '${t.substring(0, max - 1)}…';

  // ---------- Guardados (marcadores) ----------

  CollectionReference<Map<String, dynamic>> get _guardadosRef => _users.doc(uid).collection('guardados');

  /// Guarda o quita una publicación de mis Guardados. Devuelve si queda guardada.
  Future<bool> alternarGuardado(String postId) async {
    final guardar = !guardados.value.contains(postId);
    // Se ve al momento; si falla, se deshace.
    final antes = guardados.value;
    guardados.value = guardar ? {...antes, postId} : ({...antes}..remove(postId));
    try {
      if (guardar) {
        await _guardadosRef.doc(postId).set({'fecha': FieldValue.serverTimestamp()});
      } else {
        await _guardadosRef.doc(postId).delete();
      }
    } catch (_) {
      guardados.value = antes;
      rethrow;
    }
    return guardar;
  }

  /// Mis publicaciones guardadas, de la guardada más recientemente a la más antigua.
  /// Las que se han borrado no salen (y se quitan de Guardados).
  Stream<List<Post>> postsGuardados() => _guardadosRef
          .orderBy('fecha', descending: true)
          .limit(200)
          .snapshots()
          .asyncMap((s) async {
        final docs = await Future.wait(s.docs.map((g) => _posts.doc(g.id).get()));
        final posts = <Post>[];
        for (var i = 0; i < docs.length; i++) {
          if (docs[i].exists) {
            posts.add(Post.fromDoc(docs[i]));
          } else {
            unawaited(s.docs[i].reference.delete().catchError((_) {}));
          }
        }
        return posts;
      });

  Future<List<String>> _loadOfficialIds() async {
    final q = await _users.where('official', isEqualTo: true).limit(10).get();
    return q.docs.map((d) => d.id).toList();
  }

  // ---------- Bloquear ----------

  Future<void> block(String otherId) async {
    await _users.doc(uid).collection('blocked').doc(otherId).set({'at': FieldValue.serverTimestamp()});
    final following = await _users.doc(uid).collection('following').doc(otherId).get();
    if (following.exists) await toggleFollow(otherId);
  }

  Future<void> unblock(String otherId) =>
      _users.doc(uid).collection('blocked').doc(otherId).delete();

  // ---------- Eliminar cuenta ----------

  /// Borra publicaciones, relaciones, perfil y la cuenta de Firebase Auth.
  /// [password] solo hace falta si la cuenta tiene contraseña; si entró con
  /// Google o X se le vuelve a pedir que entre con ellos.
  Future<void> deleteAccount({String? password}) async {
    final user = _auth.currentUser!;
    await _reautenticar(user, password);
    final myId = user.uid;
    final myRef = _users.doc(myId);
    final me = (await myRef.get()).data();

    // Mis publicaciones y mis fotos
    final posts = await _posts.where('authorId', isEqualTo: myId).get();
    for (final p in posts.docs) {
      final comments = await p.reference.collection('comments').get();
      await _deleteAll(comments.docs.map((d) => d.reference));
    }
    await _deleteAll(posts.docs.map((d) => d.reference));
    await _deleteFolder(_storage.ref('posts/$myId'));
    await _deleteFolder(_storage.ref('avatars/$myId'));
    await _deleteFolder(_storage.ref('covers/$myId'));
    await _deleteFolder(_storage.ref('chats/$myId'));

    // A quienes sigo: quitarme de sus seguidores y bajar su contador
    final following = await myRef.collection('following').get();
    for (final f in following.docs) {
      final batch = _db.batch();
      batch.delete(_users.doc(f.id).collection('followers').doc(myId));
      batch.update(_users.doc(f.id), {'followers': FieldValue.increment(-1)});
      try {
        await batch.commit();
      } catch (_) {
        // El otro usuario puede haber borrado ya su cuenta.
      }
    }

    // Mis subcolecciones
    // Mis comentarios en publicaciones de otros
    try {
      final myComments = await _db.collectionGroup('comments').where('authorId', isEqualTo: myId).get();
      for (final c in myComments.docs) {
        final postRef = c.reference.parent.parent!;
        final batch = _db.batch();
        batch.delete(c.reference);
        batch.update(postRef, {'commentCount': FieldValue.increment(-1)});
        try {
          await batch.commit();
        } catch (_) {
          await c.reference.delete();
        }
      }
    } catch (_) {
      // Si falta el índice, no bloqueamos el borrado de la cuenta.
    }

    // Mis conversaciones privadas: borro mis mensajes y la conversación
    try {
      final chats = await _chats.where('members', arrayContains: myId).get();
      for (final c in chats.docs) {
        final mine = await c.reference.collection('messages').where('from', isEqualTo: myId).get();
        await _deleteAll(mine.docs.map((d) => d.reference));
        await c.reference.delete();
      }
    } catch (_) {
      // No bloqueamos el borrado de la cuenta por esto.
    }

    // Mi solicitud de verificación, si la hay
    try {
      await _verificationRequests.doc(myId).delete();
    } catch (_) {}

    for (final sub in ['following', 'followers', 'blocked', 'notifications', 'guardados']) {
      final docs = await myRef.collection(sub).get();
      await _deleteAll(docs.docs.map((d) => d.reference));
    }

    final handle = me?['handle'] as String?;
    if (handle != null) await _db.collection('handles').doc(handle).delete();
    await myRef.delete();
    endSession();
    await user.delete();
  }

  Future<void> _reautenticar(User user, String? password) async {
    if (usesPassword) {
      await user.reauthenticateWithCredential(
          EmailAuthProvider.credential(email: user.email!, password: password ?? ''));
    } else if (_usa('google.com')) {
      if (kIsWeb) {
        await user.reauthenticateWithPopup(GoogleAuthProvider());
      } else {
        await user.reauthenticateWithCredential(await _credencialGoogle());
      }
    } else if (_usa('twitter.com')) {
      if (kIsWeb) {
        await user.reauthenticateWithPopup(TwitterAuthProvider());
      } else {
        await user.reauthenticateWithProvider(TwitterAuthProvider());
      }
    }
  }

  /// Borra una carpeta de Storage con todo lo que contenga.
  Future<void> _deleteFolder(Reference folder) async {
    try {
      final list = await folder.listAll();
      for (final item in list.items) {
        await item.delete();
      }
      for (final sub in list.prefixes) {
        await _deleteFolder(sub);
      }
    } catch (_) {
      // Si no hay nada que borrar, seguimos.
    }
  }

  Future<void> _deleteAll(Iterable<DocumentReference> refs) async {
    final list = refs.toList();
    for (var i = 0; i < list.length; i += 400) {
      final batch = _db.batch();
      for (final r in list.skip(i).take(400)) {
        batch.delete(r);
      }
      await batch.commit();
    }
  }

  // ---------- Usuarios ----------

  Stream<Map<String, dynamic>?> user(String userId) =>
      _users.doc(userId).snapshots().map((d) => _enMemoria(userId).value = d.data());

  final _perfiles = <String, ValueNotifier<Map<String, dynamic>?>>{};
  ValueNotifier<Map<String, dynamic>?> _enMemoria(String userId) =>
      _perfiles.putIfAbsent(userId, () => ValueNotifier(null));

  /// Lo último que [user] ha leído de esa persona en esta sesión, para quien no la ha
  /// pedido (las citas). Nunca pregunta al servidor, así que no gasta lecturas. Null
  /// mientras no se haya leído.
  ValueListenable<Map<String, dynamic>?> userEnMemoria(String userId) => _enMemoria(userId);

  /// Identificador de la cuenta con ese @usuario, o null si no existe.
  Future<String?> userIdByHandle(String handle) async {
    final d = await _db.collection('handles').doc(normalizeHandle(handle)).get();
    return d.data()?['uid'] as String?;
  }

  Future<void> updateProfile({required String name, required String bio}) =>
      _users.doc(uid).update({'name': name.trim(), 'bio': bio.trim()});

  // ---------- Insignias ----------

  Future<void> ocultarInsignias(bool ocultar) => _users.doc(uid).update({'ocultarInsignias': ocultar});

  /// Da o quita la insignia de Colaborador (solo @zurdo; lo comprueba el servidor).
  Future<void> darColaborador(String userId, bool dar) async {
    try {
      await FirebaseFunctions.instanceFor(region: 'europe-southwest1')
          .httpsCallable('darColaborador')
          .call<Map<String, dynamic>>({'uid': userId, 'dar': dar});
    } on FirebaseFunctionsException catch (e) {
      debugPrint('darColaborador: ${e.code} ${e.message}');
      throw ZurdoException(switch (e.code) {
        'permission-denied' || 'not-found' => e.message ?? 'No se pudo cambiar la insignia',
        _ => 'No se pudo cambiar la insignia. Inténtalo de nuevo',
      });
    }
  }

  // ---------- Fotos ----------

  final _picker = ImagePicker();

  /// Reducimos las fotos al elegirlas: menos espera al subir y menos gasto en Storage.
  Future<XFile?> pickImage() =>
      _picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);

  Future<List<XFile>> pickImages({int limit = maxImages}) async {
    if (limit < 1) return const [];
    final files = limit == 1
        ? [if (await pickImage() case final f?) f]
        : await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 80, limit: limit);
    return files.take(limit).toList();
  }

  /// Elige un vídeo de la galería. Si se graba con la cámara, se corta en 1 minuto.
  Future<XFile?> pickVideo() => _picker.pickVideo(source: ImageSource.gallery, maxDuration: maxVideoDuration);

  Future<String> _uploadVideo(Reference ref, XFile file) async {
    final ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : 'mp4';
    final type = switch (ext) {
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      '3gp' => 'video/3gpp',
      'mkv' => 'video/x-matroska',
      _ => 'video/mp4',
    };
    if (await file.length() > maxVideoBytes) {
      throw ZurdoException('El vídeo es demasiado grande (máx. $maxVideoMb MB)');
    }
    await subirVideo(ref, file, SettableMetadata(contentType: type));
    return ref.getDownloadURL();
  }

  Future<String> _upload(Reference ref, XFile file) async {
    final ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : 'jpg';
    final type = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'heic' || 'heif' => 'image/heic',
      _ => 'image/jpeg',
    };
    final bytes = await file.readAsBytes();
    if (bytes.length > maxImageBytes) throw ZurdoException('La foto es demasiado grande (máx. 5 MB)');
    await ref.putData(bytes, SettableMetadata(contentType: type));
    return ref.getDownloadURL();
  }

  /// Descarga una foto ya publicada, para poder editarla.
  Future<Uint8List> descargarFoto(String url) async {
    final r = await http.get(Uri.parse(url));
    if (r.statusCode != 200) throw ZurdoException('No se pudo abrir la foto');
    return r.bodyBytes;
  }

  /// Sube la foto de perfil y la guarda en el perfil.
  Future<void> setProfilePhoto(XFile file) =>
      _setUserPhoto(file, carpeta: 'avatars', url: 'photoUrl', path: 'photoPath');

  Future<void> removeProfilePhoto() => _removeUserPhoto(url: 'photoUrl', path: 'photoPath');

  /// Sube la foto de portada (la de arriba del perfil) y la guarda en el perfil.
  Future<void> setCoverPhoto(XFile file) =>
      _setUserPhoto(file, carpeta: 'covers', url: 'coverUrl', path: 'coverPath');

  Future<void> removeCoverPhoto() => _removeUserPhoto(url: 'coverUrl', path: 'coverPath');

  /// [url] y [path] son los campos de users/{uid} donde se guarda.
  Future<void> _setUserPhoto(XFile file,
      {required String carpeta, required String url, required String path}) async {
    // Nombre nuevo cada vez: así nadie ve la foto antigua desde la caché.
    final ref = _storage.ref('$carpeta/$uid/${DateTime.now().millisecondsSinceEpoch}.jpg');
    final enlace = await _upload(ref, file);
    final old = (await _users.doc(uid).get()).data()?[path] as String?;
    await _users.doc(uid).update({url: enlace, path: ref.fullPath});
    if (old != null && old != ref.fullPath) {
      try {
        await _storage.ref(old).delete();
      } catch (_) {}
    }
  }

  Future<void> _removeUserPhoto({required String url, required String path}) async {
    final old = (await _users.doc(uid).get()).data()?[path] as String?;
    await _users.doc(uid).update({url: FieldValue.delete(), path: FieldValue.delete()});
    if (old != null) {
      try {
        await _storage.ref(old).delete();
      } catch (_) {}
    }
  }

  Stream<List<String>> followingIds() => _users
      .doc(uid)
      .collection('following')
      .snapshots()
      .map((s) => s.docs.map((d) => d.id).toList());

  Stream<bool> isFollowing(String otherId) => _users
      .doc(uid)
      .collection('following')
      .doc(otherId)
      .snapshots()
      .map((d) => d.exists);

  /// Quién me sigue.
  Stream<List<String>> followerIds() => _users
      .doc(uid)
      .collection('followers')
      .snapshots()
      .map((s) => s.docs.map((d) => d.id).toList());

  /// La otra persona me sigue.
  Stream<bool> followsMe(String otherId) => _users
      .doc(uid)
      .collection('followers')
      .doc(otherId)
      .snapshots()
      .map((d) => d.exists);

  /// Nos seguimos los dos: podemos escribirnos mensajes privados.
  Stream<bool> isMutual(String otherId) =>
      _combine(isFollowing(otherId), followsMe(otherId), (a, b) => a && b);

  /// Personas a las que sigo y que me siguen.
  Stream<List<String>> mutualIds() => _combine(followingIds(), followerIds(), (sigo, meSiguen) {
        final s = meSiguen.toSet();
        return sigo.where(s.contains).toList();
      });

  /// Junta dos streams y emite cuando ambos tienen valor.
  static Stream<R> _combine<A, B, R>(Stream<A> a, Stream<B> b, R Function(A, B) f) {
    late final StreamController<R> c;
    StreamSubscription<A>? sa;
    StreamSubscription<B>? sb;
    late A va;
    late B vb;
    var hayA = false, hayB = false;
    void emitir() {
      if (hayA && hayB) c.add(f(va, vb));
    }

    c = StreamController<R>(
      onListen: () {
        sa = a.listen((v) {
          va = v;
          hayA = true;
          emitir();
        }, onError: c.addError);
        sb = b.listen((v) {
          vb = v;
          hayB = true;
          emitir();
        }, onError: c.addError);
      },
      onCancel: () async {
        await sa?.cancel();
        await sb?.cancel();
      },
    );
    return c.stream;
  }

  /// Sigue o deja de seguir. Al empezar a seguir, avisa a la otra persona.
  Future<void> toggleFollow(String otherId) async {
    final nowFollowing = await _toggleFollowTx(otherId);
    if (nowFollowing) await _notify(otherId, type: 'follow');
  }

  Future<bool> _toggleFollowTx(String otherId) => _db.runTransaction((tx) async {
        final myFollowing = _users.doc(uid).collection('following').doc(otherId);
        final theirFollowers = _users.doc(otherId).collection('followers').doc(uid);
        final following = (await tx.get(myFollowing)).exists;
        final delta = following ? -1 : 1;
        if (following) {
          tx.delete(myFollowing);
          tx.delete(theirFollowers);
        } else {
          tx.set(myFollowing, {'at': FieldValue.serverTimestamp()});
          tx.set(theirFollowers, {'at': FieldValue.serverTimestamp()});
        }
        tx.update(_users.doc(uid), {'following': FieldValue.increment(delta)});
        tx.update(_users.doc(otherId), {'followers': FieldValue.increment(delta)});
        return !following;
      });

  /// Una página de las personas a las que sigue [userId] o que le siguen, las más
  /// recientes primero. [cursor] es null cuando ya no hay más.
  Future<
      ({
        List<Map<String, dynamic>> personas,
        DocumentSnapshot<Map<String, dynamic>>? cursor,
      })> peoplePage(
    String userId,
    ListaPersonas lista, {
    DocumentSnapshot<Map<String, dynamic>>? despuesDe,
  }) async {
    const porPagina = 30; // Máximo de valores que admite Firestore en whereIn.
    var q = _users
        .doc(userId)
        .collection(lista.coleccion)
        .orderBy('at', descending: true)
        .limit(porPagina);
    if (despuesDe != null) q = q.startAfterDocument(despuesDe);
    final rel = await q.get();
    if (rel.docs.isEmpty) return (personas: <Map<String, dynamic>>[], cursor: null);

    final ids = rel.docs.map((d) => d.id).toList();
    final r = await _users.where(FieldPath.documentId, whereIn: ids).get();
    final porId = {for (final d in r.docs) d.id: d.data()};
    return (
      // whereIn no respeta el orden. Quien haya borrado su cuenta no sale.
      personas: [
        for (final id in ids)
          if (porId[id] case final datos?) {...datos, 'id': id},
      ],
      cursor: rel.docs.length < porPagina ? null : rel.docs.last,
    );
  }

  /// Busca usuarios cuyo @usuario empiece por el texto.
  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    final q = query.toLowerCase().replaceAll('@', '').trim();
    if (q.isEmpty) return const [];
    final r = await _users
        .orderBy('handle')
        .startAt([q])
        .endAt(['$q\uf8ff'])
        .limit(20)
        .get();
    return r.docs.map((d) => {...d.data(), 'id': d.id}).toList();
  }

  // ---------- Publicaciones ----------

  Stream<List<Post>> _toPosts(Query<Map<String, dynamic>> q) =>
      q.snapshots().map((s) => s.docs.map(Post.fromDoc).toList());

  Stream<List<Post>> feed() =>
      _toPosts(_posts.orderBy('createdAt', descending: true).limit(50));

  /// Firestore admite como máximo 30 valores en whereIn.
  Stream<List<Post>> followingFeed(List<String> ids) {
    if (ids.isEmpty) return Stream.value(const []);
    return _toPosts(_posts
        .where('authorId', whereIn: ids.take(30).toList())
        .orderBy('createdAt', descending: true)
        .limit(50));
  }

  /// Publicación fijada por una cuenta oficial: sale la primera en «Para ti».
  Stream<Post?> pinnedPost() => _posts
      .where('official', isEqualTo: true)
      .where('pinned', isEqualTo: true)
      .limit(1)
      .snapshots()
      .map((s) => s.docs.isEmpty ? null : Post.fromDoc(s.docs.first));

  /// Fija una publicación (solo cuentas oficiales) y quita la fijada anterior.
  Future<void> setPinned(Post post, bool pinned) async {
    final batch = _db.batch();
    if (pinned) {
      final old = await _posts.where('authorId', isEqualTo: uid).where('pinned', isEqualTo: true).get();
      for (final d in old.docs) {
        batch.update(d.reference, {'pinned': false});
      }
    }
    batch.update(_posts.doc(post.id), {'pinned': pinned});
    await batch.commit();
  }

  Stream<List<Post>> userPosts(String userId) => _toPosts(_posts
      .where('authorId', isEqualTo: userId)
      .orderBy('createdAt', descending: true)
      .limit(50));

  /// Cuántas publicaciones y citas tiene una persona, sin lo compartido sin texto. Con
  /// dos consultas de conteo: no descarga nada. Null si no se puede saber (sin conexión,
  /// o si falta el índice authorId + text + quote.postId).
  Future<int?> contarPublicaciones(String userId) async {
    try {
      final suyas = _posts.where('authorId', isEqualTo: userId);
      final [todas, compartidas] = await Future.wait([
        suyas.count().get(),
        suyas.where('text', isEqualTo: '').where('quote.postId', isGreaterThan: '').count().get(),
      ]);
      final n = todas.count! - compartidas.count!;
      return n < 0 ? 0 : n;
    } catch (e) {
      debugPrint('contarPublicaciones: $e');
      return null;
    }
  }

  static final _urlRe = RegExp(r'https?://[^\s]+', caseSensitive: false);

  Future<int>? _totalUsuarios;

  /// Cuántas personas hay registradas en Zurdo. Consulta de conteo de Firestore:
  /// no descarga los perfiles. Se pide una vez por sesión.
  Future<int> totalUsers() => _totalUsuarios ??= _contarUsuarios();

  Future<int> _contarUsuarios() async {
    try {
      return (await _users.count().get()).count ?? 0;
    } catch (_) {
      _totalUsuarios = null; // Se vuelve a intentar la próxima vez.
      return 0;
    }
  }

  /// Devuelve el enlace limpio o lanza un error si no es válido.
  static String? normalizeLink(String? raw) {
    var l = raw?.trim() ?? '';
    if (l.isEmpty) return null;
    if (!l.toLowerCase().startsWith('http')) l = 'https://$l';
    final uri = Uri.tryParse(l);
    if (uri == null || !uri.hasAuthority || !uri.host.contains('.')) {
      throw ZurdoException('El enlace no es válido');
    }
    if (l.length > maxLinkChars) throw ZurdoException('El enlace es demasiado largo');
    return l;
  }

  /// Publica y devuelve el id de la publicación nueva.
  Future<String> publish({
    required String text,
    List<XFile> images = const [],
    XFile? video,
    String? link,
    String? linkCredit,
    Quote? quote,
    EncuestaNueva? encuesta,
  }) async {
    final t = text.trim();
    // Si no se añadió enlace aparte, usamos el primero que haya en el texto.
    final l = normalizeLink(link) ?? _urlRe.firstMatch(t)?.group(0);
    final credit = linkCredit?.trim() ?? '';
    if (t.isEmpty && images.isEmpty && video == null && l == null && quote == null) {
      throw ZurdoException('La publicación está vacía');
    }
    if (t.length > maxCharsPublicar) throw ZurdoException('Máximo $maxCharsPublicar caracteres');
    if (images.length > maxImages) throw ZurdoException('Máximo $maxImages fotos');
    if (video != null && images.isNotEmpty) throw ZurdoException('Pon fotos o un vídeo, no las dos cosas');
    if (credit.length > 80) throw ZurdoException('El autor original es demasiado largo');
    if (encuesta != null) {
      if (t.isEmpty) throw ZurdoException('Escribe la pregunta de la encuesta');
      if (encuesta.error case final e?) throw ZurdoException(e);
    }
    final me = (await _users.doc(uid).get()).data();
    if (me == null) throw ZurdoException('No se encontró tu perfil');

    final ref = _posts.doc();
    final urls = <String>[];
    String? videoUrl;
    try {
      for (var i = 0; i < images.length; i++) {
        urls.add(await _upload(_storage.ref('posts/$uid/${ref.id}/$i'), images[i]));
      }
      if (video != null) videoUrl = await _uploadVideo(_storage.ref('posts/$uid/${ref.id}/video'), video);
      await ref.set({
        'authorId': uid,
        'authorName': me['name'],
        'authorHandle': me['handle'],
        'text': t,
        'likeCount': 0,
        'createdAt': FieldValue.serverTimestamp(),
        if (urls.isNotEmpty) 'imageUrls': urls,
        if (videoUrl != null) 'videoUrl': videoUrl,
        if (l != null) 'link': l,
        if (l != null && credit.isNotEmpty) 'linkCredit': credit,
        if (me['official'] == true) 'official': true,
        if (me['official'] != true && isVerified(me)) 'verified': true,
        if (quote != null) 'quote': quote.toMap(),
        if (encuesta != null) 'encuesta': encuesta.toMap(),
      });
    } catch (_) {
      await _deleteFolder(_storage.ref('posts/$uid/${ref.id}'));
      rethrow;
    }
    return ref.id;
  }

  /// Comparte (como un retweet) una publicación o, si [comment] no es null, un
  /// comentario o respuesta de esa publicación. [text] es la cita opcional.
  Future<void> repost({required Post post, Comment? comment, String text = ''}) async {
    final Quote quote;
    if (comment != null) {
      quote = Quote(
        postId: post.id,
        commentId: comment.id,
        authorId: comment.authorId,
        authorName: comment.authorName,
        authorHandle: comment.authorHandle,
        text: comment.text,
      );
    } else if (post.isPlainRepost) {
      // Compartir algo que ya era un «compartido» comparte lo original.
      quote = post.quote!;
    } else {
      quote = Quote(
        postId: post.id,
        authorId: post.authorId,
        authorName: post.authorName,
        authorHandle: post.authorHandle,
        text: _recortar(
            post.text.isNotEmpty ? post.text : (post.link ?? (post.videoUrl != null ? '🎥 Vídeo' : '')), 500),
        imageUrl: post.imageUrls.isEmpty ? null : post.imageUrls.first,
      );
    }
    final newId = await publish(text: text, quote: quote);
    if (quote.authorId != uid) {
      await _notify(quote.authorId,
          type: 'repost', postId: newId, text: text.trim().isEmpty ? quote.text : text.trim());
    }
  }

  /// Cambia el texto y, si se pasan [fotos], las fotos de una publicación mía (también
  /// citas). Vídeo, enlace y cita no se tocan; la fecha, la posición en el feed, los
  /// «me gusta», los comentarios y los guardados tampoco. Las copias del texto y de la
  /// foto en citas y avisos de otras personas las pone al día una Cloud Function
  /// (copiasAlEditarPost), que después borra de Storage las fotos que ya nadie usa.
  Future<void> editPost(Post post, String text, {List<FotoPublicacion>? fotos}) async {
    if (post.authorId != uid) throw ZurdoException('Solo puedes editar tus publicaciones');
    if (post.encuesta != null) throw ZurdoException('Una publicación con encuesta no se puede editar');
    final t = text.trim();
    if (t.length > maxCharsPublicar) throw ZurdoException('Máximo $maxCharsPublicar caracteres');
    final cambianFotos = fotos != null && !listEquals([for (final f in fotos) f.url], post.imageUrls);
    final quedanFotos = cambianFotos ? fotos.isNotEmpty : post.imageUrls.isNotEmpty;
    final tieneAlgoMas = quedanFotos || post.videoUrl != null || post.link != null || post.quote != null;
    if (t.isEmpty && !tieneAlgoMas) throw ZurdoException('La publicación no puede quedar vacía');
    if (t == post.text && !cambianFotos) return;
    if (!cambianFotos) {
      await _posts.doc(post.id).update({'text': t, 'editedAt': FieldValue.serverTimestamp()});
      return;
    }
    if (fotos.length > maxImages) throw ZurdoException('Máximo $maxImages fotos');
    if (post.videoUrl != null && fotos.isNotEmpty) {
      throw ZurdoException('Pon fotos o un vídeo, no las dos cosas');
    }

    // Primero se suben las nuevas, con un nombre que no pisa a ninguna: hasta que la
    // publicación cambia, todo el mundo sigue viendo las de antes.
    final sello = DateTime.now().millisecondsSinceEpoch;
    final subidas = <Reference>[];
    try {
      final urls = <String>[];
      for (var i = 0; i < fotos.length; i++) {
        final f = fotos[i];
        if (f.url case final url?) {
          urls.add(url);
          continue;
        }
        final ref = _storage.ref('posts/$uid/${post.id}/${sello}_$i');
        subidas.add(ref);
        urls.add(await _upload(ref, f.archivo!));
      }
      await _posts.doc(post.id).update({
        'text': t,
        'editedAt': FieldValue.serverTimestamp(),
        'imageUrls': urls.isEmpty ? FieldValue.delete() : urls,
      });
    } catch (_) {
      // No se guardó: las recién subidas no las usa nadie.
      for (final ref in subidas) {
        try {
          await ref.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<void> deletePost(String postId) async {
    final comments = await _posts.doc(postId).collection('comments').get();
    await _deleteAll(comments.docs.map((d) => d.reference));
    await _posts.doc(postId).delete();
    await _deleteFolder(_storage.ref('posts/$uid/$postId'));
  }

  Stream<bool> isLiked(String postId) => _posts
      .doc(postId)
      .collection('likes')
      .doc(uid)
      .snapshots()
      .map((d) => d.exists);

  Future<void> toggleLike(String postId) => _db.runTransaction((tx) async {
        final likeRef = _posts.doc(postId).collection('likes').doc(uid);
        final liked = (await tx.get(likeRef)).exists;
        if (liked) {
          tx.delete(likeRef);
        } else {
          tx.set(likeRef, {'at': FieldValue.serverTimestamp()});
        }
        tx.update(_posts.doc(postId), {'likeCount': FieldValue.increment(liked ? -1 : 1)});
      });

  // ---------- Una publicación y sus comentarios ----------

  Stream<Post?> post(String postId) =>
      _posts.doc(postId).snapshots().map((d) => d.exists ? Post.fromDoc(d) : null);

  Stream<List<Comment>> comments(String postId) => _posts
      .doc(postId)
      .collection('comments')
      .orderBy('createdAt')
      .limit(200)
      .snapshots()
      .map((s) => s.docs.map(Comment.fromDoc).toList());

  /// Comenta una publicación. Si [replyTo] no es null, responde a ese comentario
  /// (y se puede responder a una respuesta, sin límite de niveles).
  Future<void> addComment(Post post, String text, {Comment? replyTo}) async {
    final t = text.trim();
    if (t.isEmpty) throw ZurdoException('El comentario está vacío');
    if (t.length > maxChars) throw ZurdoException('Máximo $maxChars caracteres');
    final me = (await _users.doc(uid).get()).data();
    if (me == null) throw ZurdoException('No se encontró tu perfil');
    final batch = _db.batch();
    batch.set(_posts.doc(post.id).collection('comments').doc(), {
      'authorId': uid,
      'authorName': me['name'],
      'authorHandle': me['handle'],
      'text': t,
      'createdAt': FieldValue.serverTimestamp(),
      if (replyTo != null) 'parentId': replyTo.id,
      if (replyTo != null) 'replyToId': replyTo.authorId,
      if (replyTo != null) 'replyToHandle': replyTo.authorHandle,
    });
    batch.update(_posts.doc(post.id), {'commentCount': FieldValue.increment(1)});
    await batch.commit();
    // Avisos: a quien escribió el comentario respondido y al dueño de la publicación.
    if (replyTo != null && replyTo.authorId != uid) {
      await _notify(replyTo.authorId, type: 'reply', postId: post.id, text: t, me: me);
    }
    if (post.authorId != uid && post.authorId != replyTo?.authorId) {
      await _notify(post.authorId, type: 'comment', postId: post.id, text: t, me: me);
    }
  }

  /// Cambia el texto de un comentario o respuesta míos (mismo límite que al comentar).
  Future<void> editComment(String postId, Comment comment, String text) async {
    if (comment.authorId != uid) throw ZurdoException('Solo puedes editar tus comentarios');
    final t = text.trim();
    if (t.isEmpty) throw ZurdoException('El comentario está vacío');
    if (t.length > maxChars) throw ZurdoException('Máximo $maxChars caracteres');
    if (t == comment.text) return;
    await _commentRef(postId, comment.id).update({'text': t, 'editedAt': FieldValue.serverTimestamp()});
  }

  /// Borra un comentario (el suyo, o cualquiera si la publicación es mía).
  Future<void> deleteComment(String postId, String commentId) async {
    final batch = _db.batch();
    batch.delete(_posts.doc(postId).collection('comments').doc(commentId));
    batch.update(_posts.doc(postId), {'commentCount': FieldValue.increment(-1)});
    await batch.commit();
  }

  // ---------- «Me gusta» en comentarios y respuestas ----------

  DocumentReference<Map<String, dynamic>> _commentRef(String postId, String commentId) =>
      _posts.doc(postId).collection('comments').doc(commentId);

  Stream<bool> isCommentLiked(String postId, String commentId) => _commentRef(postId, commentId)
      .collection('likes')
      .doc(uid)
      .snapshots()
      .map((d) => d.exists);

  Future<void> toggleCommentLike(String postId, String commentId) => _db.runTransaction((tx) async {
        final ref = _commentRef(postId, commentId);
        final likeRef = ref.collection('likes').doc(uid);
        final liked = (await tx.get(likeRef)).exists;
        if (liked) {
          tx.delete(likeRef);
        } else {
          tx.set(likeRef, {'at': FieldValue.serverTimestamp()});
        }
        tx.update(ref, {'likeCount': FieldValue.increment(liked ? -1 : 1)});
      });

  // ---------- Avisos ----------

  CollectionReference<Map<String, dynamic>> get _myNotifications =>
      _users.doc(uid).collection('notifications');

  /// Deja un aviso a otra persona. Si falla, no molesta al usuario.
  Future<void> _notify(String toId, {required String type, String? postId, String? text, Map<String, dynamic>? me}) async {
    if (toId == uid) return;
    try {
      me ??= (await _users.doc(uid).get()).data();
      if (me == null) return;
      await _users.doc(toId).collection('notifications').add({
        'type': type,
        'fromId': uid,
        'fromName': me['name'],
        'fromHandle': me['handle'],
        if (postId != null) 'postId': postId,
        if (text != null) 'text': text.length > 120 ? '${text.substring(0, 117)}...' : text,
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Stream<List<AppNotification>> notifications() => _myNotifications
      .orderBy('createdAt', descending: true)
      .limit(100)
      .snapshots()
      .map((s) => s.docs.map(AppNotification.fromDoc).toList());

  Stream<int> unreadCount() => _myNotifications
      .where('read', isEqualTo: false)
      .limit(99)
      .snapshots()
      .map((s) => s.docs.length);

  Future<void> markAllRead() async {
    final unread = await _myNotifications.where('read', isEqualTo: false).limit(400).get();
    if (unread.docs.isEmpty) return;
    final batch = _db.batch();
    for (final d in unread.docs) {
      batch.update(d.reference, {'read': true});
    }
    await batch.commit();
  }

  // ---------- Mensajes privados ----------
  // Solo entre personas que se siguen mutuamente (lo comprueban también las reglas).

  static const maxMessageChars = 1000;

  CollectionReference<Map<String, dynamic>> get _chats => _db.collection('chats');

  /// Id de la conversación con otra persona: los dos uids ordenados.
  String chatIdWith(String otherId) {
    final ids = [uid, otherId]..sort();
    return ids.join('_');
  }

  /// Mis conversaciones, la más reciente primero.
  Stream<List<Chat>> chats() => _chats
      .where('members', arrayContains: uid)
      .limit(200)
      .snapshots()
      .map((s) => s.docs.map(Chat.fromDoc).toList()..sort((a, b) => b.lastAt.compareTo(a.lastAt)));

  /// Conversaciones con mensajes sin leer (sin contar a los bloqueados).
  Stream<int> unreadChats() => chats().map((list) {
        final me = uid;
        return list.where((c) => c.unreadFor(me) && !blocked.value.contains(c.otherId(me))).length;
      });

  Stream<Chat?> chat(String chatId) =>
      _chats.doc(chatId).snapshots().map((d) => d.exists ? Chat.fromDoc(d) : null);

  Stream<List<Message>> messages(String chatId) => _chats
      .doc(chatId)
      .collection('messages')
      .orderBy('createdAt', descending: true)
      .limit(200)
      .snapshots()
      .map((s) => s.docs.map(Message.fromDoc).toList());

  /// Vista previa de un mensaje en la lista de chats: hasta 100 caracteres, o 97 más
  /// «...» sin partir un emoji. Las reglas de Firestore comprueban que coincida con el
  /// mensaje, y la función vistaPreviaAlCambiarChat la calcula igual.
  static String resumenDeMensaje(String linea) {
    if (linea.length <= 100) return linea;
    var corte = 97;
    final u = linea.codeUnitAt(corte - 1);
    if (u >= 0xD800 && u <= 0xDBFF) corte--; // no dejar medio emoji
    return '${linea.substring(0, corte)}...';
  }

  /// Envía un mensaje con texto, con una foto o con las dos cosas.
  Future<void> sendMessage(String otherId, String text, {XFile? image}) async {
    final escrito = text.trim();
    final t = escrito.isEmpty && image != null ? Message.soloFoto : escrito;
    if (t.isEmpty) throw ZurdoException('El mensaje está vacío');
    if (t.length > maxMessageChars) throw ZurdoException('Máximo $maxMessageChars caracteres');
    if (blocked.value.contains(otherId)) throw ZurdoException('Has bloqueado a esta persona');
    final me = uid;
    final chatRef = _chats.doc(chatIdWith(otherId));
    final msgRef = chatRef.collection('messages').doc();
    // En la lista de conversaciones, las fotos se distinguen por la cámara.
    final linea = image != null && escrito.isNotEmpty ? '📷 $t' : t;
    final resumen = resumenDeMensaje(linea);
    final fotoRef = image == null ? null : _storage.ref('chats/$me/${chatRef.id}/${msgRef.id}');
    var enviado = false;
    try {
      final imageUrl = fotoRef == null ? null : await _upload(fotoRef, image!);
      await _db.runTransaction((tx) async {
        final existe = (await tx.get(chatRef)).exists;
        if (existe) {
          tx.update(chatRef, {
            'lastText': resumen,
            'lastFrom': me,
            'lastAt': FieldValue.serverTimestamp(),
            'lastMessageId': msgRef.id,
            'readAt.$me': FieldValue.serverTimestamp(),
          });
        } else {
          tx.set(chatRef, {
            'members': [me, otherId]..sort(),
            'lastText': resumen,
            'lastFrom': me,
            'lastAt': FieldValue.serverTimestamp(),
            'lastMessageId': msgRef.id,
            'readAt': {me: FieldValue.serverTimestamp()},
          });
        }
        tx.set(msgRef, {
          'from': me,
          'text': t,
          'createdAt': FieldValue.serverTimestamp(),
          if (imageUrl != null) 'imageUrl': imageUrl,
        });
      });
      enviado = true;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw ZurdoException('Solo puedes escribir a quien sigues y te sigue');
      }
      rethrow;
    } finally {
      // Si el mensaje no llegó a enviarse, no dejamos la foto suelta en Storage.
      if (!enviado && fotoRef != null) {
        try {
          await fotoRef.delete();
        } catch (_) {}
      }
    }
  }

  /// «Eliminar para todos» un mensaje mío: se borra de verdad la foto (en Storage) y
  /// el texto, y queda «Mensaje eliminado» en su lugar. Si era el último mensaje de la
  /// conversación, la vista previa de la lista de chats también lo dice.
  Future<void> deleteMessageForAll(String chatId, Message message) async {
    final me = uid;
    if (message.from != me) throw ZurdoException('Solo puedes eliminar tus mensajes');
    if (message.eliminado) return;
    // Primero la foto: si luego fallara Firestore, se puede volver a intentar.
    if (message.imageUrl != null) {
      try {
        await _storage.ref('chats/$me/$chatId/${message.id}').delete();
      } on FirebaseException catch (e) {
        if (e.code != 'object-not-found') rethrow;
      }
    }
    final chatRef = _chats.doc(chatId);
    final msgRef = chatRef.collection('messages').doc(message.id);
    final ultimo = await chatRef.collection('messages').orderBy('createdAt', descending: true).limit(1).get();
    final ultimoDelChat = (await chatRef.get()).data()?['lastMessageId'] as String?;
    // Si el chat dice que el último es otro (lo envió una versión antigua y aún no se ha
    // corregido), las reglas no dejarían tocar la vista previa: la arregla la función.
    final eraElUltimo = ultimo.docs.isNotEmpty &&
        ultimo.docs.first.id == message.id &&
        (ultimoDelChat == null || ultimoDelChat == message.id);
    final batch = _db.batch();
    // set() sin merge sustituye el documento entero: el texto y la URL de la foto
    // desaparecen. Remitente y fecha se copian tal cual (las reglas lo comprueban).
    final actual = (await msgRef.get()).data();
    if (actual == null) return;
    batch.set(msgRef, {
      'from': actual['from'],
      'createdAt': actual['createdAt'],
      'text': Message.textoEliminado,
      'eliminado': true,
      'eliminadoEn': FieldValue.serverTimestamp(),
    });
    if (eraElUltimo) {
      batch.update(chatRef, {'lastText': Message.textoEliminado, 'lastMessageId': message.id});
    }
    await batch.commit();
  }

  /// Marca la conversación como leída por mí.
  Future<void> markChatRead(String chatId) async {
    try {
      await _chats.doc(chatId).update({'readAt.$uid': FieldValue.serverTimestamp()});
    } catch (_) {}
  }

  // ---------- Verificación de cuentas (gratis) ----------

  static const minDiasVerificacion = 30;
  static const minPublicacionesVerificacion = 5;

  /// Cuenta verificada: la aprobó una cuenta oficial y no ha cambiado de nombre desde entonces.
  static bool isVerified(Map<String, dynamic>? u) =>
      u != null && u['verified'] == true && u['verifiedName'] == u['name'];

  CollectionReference<Map<String, dynamic>> get _verificationRequests =>
      _db.collection('verificationRequests');

  /// Código que la persona pone en la bio de otra red (X, Instagram, su web...) para
  /// demostrar que esa cuenta también es suya.
  String get verificationCode => 'zurdo-${uid.substring(0, 6).toUpperCase()}';

  /// Mi solicitud de verificación (null si no he pedido ninguna).
  Stream<Map<String, dynamic>?> myVerificationRequest() =>
      _verificationRequests.doc(uid).snapshots().map((d) => d.data());

  /// Lo que le falta a mi cuenta para poder pedir la verificación (vacía si nada).
  Future<List<String>> verificationMissing() async {
    final user = _auth.currentUser!;
    final me = (await _users.doc(uid).get()).data() ?? {};
    final faltan = <String>[];
    if (usesPassword && !user.emailVerified) faltan.add('Verificar tu correo electrónico');
    if ((me['photoUrl'] as String? ?? '').isEmpty) faltan.add('Poner una foto de perfil');
    if ((me['bio'] as String? ?? '').trim().isEmpty) faltan.add('Escribir algo en tu bio');
    final creada = (me['createdAt'] as Timestamp?)?.toDate();
    final dias = creada == null ? 0 : DateTime.now().difference(creada).inDays;
    if (dias < minDiasVerificacion) {
      final quedan = minDiasVerificacion - dias;
      faltan.add('Tener la cuenta al menos $minDiasVerificacion días '
          '(te ${quedan == 1 ? 'queda 1 día' : 'quedan $quedan días'})');
    }
    final publicaciones = (await _posts.where('authorId', isEqualTo: uid).count().get()).count ?? 0;
    if (publicaciones < minPublicacionesVerificacion) {
      faltan.add('Haber publicado al menos $minPublicacionesVerificacion veces '
          '(llevas $publicaciones)');
    }
    return faltan;
  }

  /// Envía la solicitud. [links] son enlaces a tus perfiles en otras redes o tu web.
  Future<void> requestVerification({required String reason, required List<String> links}) async {
    final r = reason.trim();
    if (r.length < 10) throw ZurdoException('Cuéntanos un poco más por qué quieres verificarte');
    if (r.length > 300) throw ZurdoException('El motivo puede tener como máximo 300 caracteres');
    final enlaces = <String>[];
    for (final l in links) {
      final n = normalizeLink(l);
      if (n != null && !enlaces.contains(n)) enlaces.add(n);
    }
    if (enlaces.isEmpty) throw ZurdoException('Añade al menos un enlace a otra red o a tu web');
    if (enlaces.length > 3) throw ZurdoException('Como máximo 3 enlaces');
    final me = (await _users.doc(uid).get()).data();
    if (me == null) throw ZurdoException('No se encontró tu perfil');
    final ref = _verificationRequests.doc(uid);
    // Si ya había una (rechazada), se borra para poder pedirla de nuevo.
    if ((await ref.get()).exists) await ref.delete();
    await ref.set({
      'uid': uid,
      'name': me['name'],
      'handle': me['handle'],
      'reason': r,
      'links': enlaces,
      'code': verificationCode,
      'status': 'pendiente',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Retira mi solicitud pendiente.
  Future<void> cancelVerificationRequest() => _verificationRequests.doc(uid).delete();

  /// Solicitudes pendientes (solo las ven las cuentas oficiales), las más antiguas primero.
  Stream<List<Map<String, dynamic>>> pendingVerificationRequests() => _verificationRequests
      .where('status', isEqualTo: 'pendiente')
      .snapshots()
      .map((s) {
        final list = s.docs.map((d) => {...d.data(), 'id': d.id}).toList();
        DateTime fecha(Map<String, dynamic> m) =>
            (m['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
        list.sort((a, b) => fecha(a).compareTo(fecha(b)));
        return list;
      });

  /// Aprueba o rechaza una solicitud (solo cuentas oficiales) y avisa a la persona.
  Future<void> reviewVerification(String userId, {required bool approve, String note = ''}) async {
    final u = (await _users.doc(userId).get()).data();
    if (u == null) throw ZurdoException('Ese usuario ya no existe');
    final n = note.trim();
    if (n.length > 200) throw ZurdoException('La nota puede tener como máximo 200 caracteres');
    final batch = _db.batch();
    if (approve) {
      batch.update(_users.doc(userId), {
        'verified': true,
        'verifiedName': u['name'],
        'verifiedAt': FieldValue.serverTimestamp(),
      });
    }
    batch.update(_verificationRequests.doc(userId), {
      'status': approve ? 'aprobada' : 'rechazada',
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewedBy': uid,
      if (n.isNotEmpty) 'note': n,
    });
    await batch.commit();
    await _notify(userId,
        type: 'verificacion',
        text: approve
            ? 'Tu cuenta ya está verificada'
            : 'No hemos podido verificar tu cuenta${n.isEmpty ? '' : ': $n'}');
  }

  /// Quita la insignia a una cuenta verificada (solo cuentas oficiales).
  Future<void> removeVerification(String userId) =>
      _users.doc(userId).update({'verified': false});

  /// Obligatorio en Google Play para apps con contenido de usuarios.
  Future<void> report(Post post, String reason) => _db.collection('reports').add({
        'postId': post.id,
        'authorId': post.authorId,
        'text': post.text,
        'reason': reason,
        'reporterId': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
}
