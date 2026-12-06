import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/post.dart';

class ZurdoException implements Exception {
  ZurdoException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Todo el acceso a Firebase de la app.
class ZurdoService {
  ZurdoService._();
  static final instance = ZurdoService._();

  static const maxChars = 280;

  final _db = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;

  String get uid => _auth.currentUser!.uid;
  CollectionReference<Map<String, dynamic>> get _posts => _db.collection('posts');
  CollectionReference<Map<String, dynamic>> get _users => _db.collection('users');

  // ---------- Cuenta ----------

  Future<void> signUp({
    required String email,
    required String password,
    required String name,
    required String handle,
  }) async {
    final h = handle.toLowerCase().replaceAll('@', '').trim();
    if (name.trim().isEmpty) throw ZurdoException('Escribe tu nombre');
    if (!RegExp(r'^[a-z0-9_]{3,15}$').hasMatch(h)) {
      throw ZurdoException('El usuario debe tener de 3 a 15 letras, números o _');
    }
    final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
    final newUid = cred.user!.uid;
    try {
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
    } catch (_) {
      // Si el usuario ya existía, deshacemos la cuenta recién creada.
      await cred.user!.delete();
      rethrow;
    }
  }

  Future<void> signIn(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email.trim(), password: password);

  Future<void> signOut() => _auth.signOut();

  // ---------- Sesión: lista de bloqueados siempre a mano ----------

  /// Usuarios que he bloqueado. Las listas de publicaciones los filtran.
  final blocked = ValueNotifier<Set<String>>({});
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _blockedSub;

  void startSession() {
    _blockedSub?.cancel();
    _blockedSub = _users.doc(uid).collection('blocked').snapshots().listen(
        (s) => blocked.value = s.docs.map((d) => d.id).toSet());
  }

  void endSession() {
    _blockedSub?.cancel();
    _blockedSub = null;
    blocked.value = {};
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
  Future<void> deleteAccount(String password) async {
    final user = _auth.currentUser!;
    await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password));
    final myId = user.uid;
    final myRef = _users.doc(myId);
    final me = (await myRef.get()).data();

    // Mis publicaciones
    final posts = await _posts.where('authorId', isEqualTo: myId).get();
    await _deleteAll(posts.docs.map((d) => d.reference));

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
    for (final sub in ['following', 'followers', 'blocked']) {
      final docs = await myRef.collection(sub).get();
      await _deleteAll(docs.docs.map((d) => d.reference));
    }

    final handle = me?['handle'] as String?;
    if (handle != null) await _db.collection('handles').doc(handle).delete();
    await myRef.delete();
    endSession();
    await user.delete();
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
      _users.doc(userId).snapshots().map((d) => d.data());

  Future<void> updateProfile({required String name, required String bio}) =>
      _users.doc(uid).update({'name': name.trim(), 'bio': bio.trim()});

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

  Future<void> toggleFollow(String otherId) => _db.runTransaction((tx) async {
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
      });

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

  Stream<List<Post>> userPosts(String userId) => _toPosts(_posts
      .where('authorId', isEqualTo: userId)
      .orderBy('createdAt', descending: true)
      .limit(50));

  Future<void> publish(String text) async {
    final t = text.trim();
    if (t.isEmpty) throw ZurdoException('La publicación está vacía');
    if (t.length > maxChars) throw ZurdoException('Máximo $maxChars caracteres');
    final me = (await _users.doc(uid).get()).data();
    if (me == null) throw ZurdoException('No se encontró tu perfil');
    await _posts.add({
      'authorId': uid,
      'authorName': me['name'],
      'authorHandle': me['handle'],
      'text': t,
      'likeCount': 0,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deletePost(String postId) => _posts.doc(postId).delete();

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
