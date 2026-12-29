// Pruebas de firestore.rules para «Editar» (publicaciones, citas, comentarios y
// respuestas) y «Eliminar para todos» (mensajes privados), con dos cuentas: ana y beto.
// Se ejecutan en el emulador:  npm test  (desde esta carpeta).

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getCountFromServer,
  getDocs,
  collection,
  collectionGroup,
  increment,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';

const ELIMINADO = 'Mensaje eliminado';
const antiguo = Timestamp.fromDate(new Date('2026-12-01T10:00:00Z'));
const fijo = Timestamp.fromDate(new Date('2026-12-20T10:00:00Z'));
const fotoUrl = 'https://firebasestorage.googleapis.com/v0/b/x/o/chats%2Fana%2Fana_beto%2Fm1';

let env;
const token = { email_verified: true, firebase: { sign_in_provider: 'password' } };
const como = (uid) => env.authenticatedContext(uid, token).firestore();

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-zurdo',
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
});
after(() => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const usuario = (uid, extra = {}) =>
      setDoc(doc(db, 'users', uid), { name: uid, handle: uid, createdAt: antiguo, ...extra });
    await usuario('ana');
    await usuario('beto');
    await usuario('zurdo', { official: true });
    // Se siguen mutuamente (para los mensajes).
    await setDoc(doc(db, 'users/ana/following/beto'), {});
    await setDoc(doc(db, 'users/beto/following/ana'), {});

    const post = (id, extra) =>
      setDoc(doc(db, 'posts', id), {
        authorId: 'ana', authorName: 'ana', authorHandle: 'ana', text: 'hola',
        likeCount: 0, createdAt: antiguo, ...extra,
      });
    await post('p1', {});
    await post('pFoto', { imageUrls: [fotoUrl] });
    await post('pVideo', { videoUrl: fotoUrl });
    await post('pCita', { text: 'mi cita', quote: { postId: 'p1', authorId: 'ana', authorHandle: 'ana', text: 'hola' } });
    await post('pZurdo', { authorId: 'zurdo', authorHandle: 'zurdo', official: true });
    // Publicación antigua, sin los campos nuevos.
    await setDoc(doc(db, 'posts/p1/comments/c1'), {
      authorId: 'ana', authorName: 'ana', authorHandle: 'ana', text: 'comentario', createdAt: antiguo, likeCount: 0,
    });
    await setDoc(doc(db, 'posts/p1/comments/r1'), {
      authorId: 'ana', authorName: 'ana', authorHandle: 'ana', text: 'respuesta', createdAt: antiguo,
      parentId: 'c1', replyToId: 'ana', replyToHandle: 'ana', likeCount: 0,
    });

    await setDoc(doc(db, 'chats/ana_beto'), {
      members: ['ana', 'beto'], lastText: '📷 hola', lastFrom: 'ana', lastAt: antiguo, readAt: {},
    });
    await setDoc(doc(db, 'chats/ana_beto/messages/m1'), {
      from: 'ana', text: 'hola', createdAt: antiguo, imageUrl: fotoUrl,
    });
    await setDoc(doc(db, 'chats/ana_beto/messages/m2'), { from: 'beto', text: 'qué tal', createdAt: antiguo });
  });
});

const editar = (db, ruta, texto, editedAt = serverTimestamp()) =>
  updateDoc(doc(db, ruta), { text: texto, editedAt });

describe('Editar publicaciones y citas', () => {
  test('el autor edita el texto', () => assertSucceeds(editar(como('ana'), 'posts/p1', 'hola, editado')));
  test('el autor edita el texto de una cita', () => assertSucceeds(editar(como('ana'), 'posts/pCita', 'otra')));
  test('el autor puede editar varias veces', async () => {
    await assertSucceeds(editar(como('ana'), 'posts/p1', 'uno'));
    await assertSucceeds(editar(como('ana'), 'posts/p1', 'dos'));
  });
  test('otra persona no puede editar', () => assertFails(editar(como('beto'), 'posts/p1', 'jaja')));
  test('sin sesión no se puede editar', () =>
    assertFails(updateDoc(doc(env.unauthenticatedContext().firestore(), 'posts/p1'), { text: 'x', editedAt: serverTimestamp() })));
  test('editedAt tiene que ser la hora del servidor', () =>
    assertFails(editar(como('ana'), 'posts/p1', 'x', fijo)));
  test('no se puede tocar nada más (me gusta)', () =>
    assertFails(updateDoc(doc(como('ana'), 'posts/p1'), { text: 'x', editedAt: serverTimestamp(), likeCount: 99 })));
  test('una lista de fotos vacía no vale (se quita el campo)', () =>
    assertFails(updateDoc(doc(como('ana'), 'posts/pFoto'), { text: 'x', editedAt: serverTimestamp(), imageUrls: [] })));
  test('no se puede cambiar la cita', () =>
    assertFails(updateDoc(doc(como('ana'), 'posts/pCita'), { text: 'x', editedAt: serverTimestamp(), 'quote.postId': 'otra' })));
  test('no se puede cambiar la fecha', () =>
    assertFails(updateDoc(doc(como('ana'), 'posts/p1'), { text: 'x', editedAt: serverTimestamp(), createdAt: fijo })));
  test('límite de 280 caracteres', async () => {
    await assertSucceeds(editar(como('ana'), 'posts/p1', 'a'.repeat(280)));
    await assertFails(editar(como('ana'), 'posts/p1', 'a'.repeat(281)));
  });
  test('@zurdo (oficial) edita hasta 5.000', async () => {
    await assertSucceeds(editar(como('zurdo'), 'posts/pZurdo', 'a'.repeat(5000)));
    await assertFails(editar(como('zurdo'), 'posts/pZurdo', 'a'.repeat(5001)));
  });
  test('@zurdo edita un post largo (más de 300) y una cuenta normal no puede pasar de 280', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      updateDoc(doc(ctx.firestore(), 'posts/pZurdo'), { text: 'z'.repeat(2000) }));
    await assertSucceeds(editar(como('zurdo'), 'posts/pZurdo', 'z'.repeat(1800) + ' editado'));
    await assertSucceeds(editar(como('zurdo'), 'posts/pZurdo', 'z'.repeat(301)));
    await assertFails(editar(como('ana'), 'posts/p1', 'a'.repeat(301)));
  });
  test('vacía solo si lleva foto, vídeo, enlace o cita', async () => {
    await assertFails(editar(como('ana'), 'posts/p1', ''));
    await assertSucceeds(editar(como('ana'), 'posts/pFoto', ''));
  });
  test('los «me gusta» siguen funcionando', async () => {
    const db = como('beto');
    const b = writeBatch(db);
    b.set(doc(db, 'posts/p1/likes/beto'), {});
    b.update(doc(db, 'posts/p1'), { likeCount: increment(1) });
    await assertSucceeds(b.commit());
  });
  test('el contador de comentarios sigue funcionando', () =>
    assertSucceeds(updateDoc(doc(como('beto'), 'posts/p1'), { commentCount: increment(1) })));
  test('una publicación antigua sin editedAt se lee igual', () =>
    assertSucceeds(getDoc(doc(como('beto'), 'posts/p1'))));
});

describe('Editar las fotos de una publicación', () => {
  const nueva = (n, { uid = 'ana', post = 'pFoto' } = {}) =>
    `https://firebasestorage.googleapis.com/v0/b/x/o/posts%2F${uid}%2F${post}%2F${n}?alt=media&token=t`;
  const fotos = (uid, post, imageUrls, extra = {}) =>
    updateDoc(doc(como(uid), 'posts', post), { text: 'hola', editedAt: serverTimestamp(), imageUrls, ...extra });

  test('cambiar la foto', () => assertSucceeds(fotos('ana', 'pFoto', [nueva('1_0')])));
  test('añadir fotos conservando la que había', () =>
    assertSucceeds(fotos('ana', 'pFoto', [fotoUrl, nueva('1_1'), nueva('1_2'), nueva('1_3')])));
  test('añadir una foto a una publicación que no tenía', () =>
    assertSucceeds(fotos('ana', 'p1', [nueva('1_0', { post: 'p1' })])));
  test('quitar la foto si queda texto', () => assertSucceeds(fotos('ana', 'pFoto', deleteField())));
  test('no se puede quitar la foto si queda vacía', () =>
    assertFails(fotos('ana', 'pFoto', deleteField(), { text: '' })));
  test('como mucho 4', () =>
    assertFails(fotos('ana', 'pFoto', [fotoUrl, nueva('1'), nueva('2'), nueva('3'), nueva('4')])));
  test('otra persona no puede', () =>
    assertFails(fotos('beto', 'pFoto', [nueva('1_0', { uid: 'beto' })])));
  test('hay que marcarla como editada', async () => {
    await assertFails(updateDoc(doc(como('ana'), 'posts/pFoto'), { imageUrls: [nueva('1_0')] }));
    await assertFails(fotos('ana', 'pFoto', [nueva('1_0')], { editedAt: fijo }));
  });
  test('no valen fotos de otra web, de otra persona ni de otra publicación', async () => {
    await assertFails(fotos('ana', 'pFoto', ['https://ejemplo.es/a.jpg']));
    await assertFails(fotos('ana', 'pFoto', [nueva('1', { uid: 'beto' })]));
    await assertFails(fotos('ana', 'pFoto', [nueva('1', { post: 'p1' })]));
    await assertFails(fotos('ana', 'pFoto', [fotoUrl, 7]));
  });
  test('no se añaden fotos a una publicación con vídeo', () =>
    assertFails(fotos('ana', 'pVideo', [nueva('1', { post: 'pVideo' })])));
  test('no se cuela otro cambio con las fotos', () =>
    assertFails(fotos('ana', 'pFoto', [nueva('1_0')], { likeCount: 50 })));
});

describe('Encuestas', () => {
  const publicar = (encuesta, extra = {}) => setDoc(doc(como('ana'), 'posts/nueva'), {
    authorId: 'ana', authorName: 'ana', authorHandle: 'ana', text: '¿Café o té?', likeCount: 0,
    createdAt: serverTimestamp(), encuesta, ...extra,
  });
  const buena = { opciones: ['Café', 'Té'], dias: 3 };
  beforeEach(() => env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'posts/enc'), {
      authorId: 'ana', authorName: 'ana', authorHandle: 'ana', text: '¿Café o té?', likeCount: 0,
      createdAt: antiguo, encuesta: buena,
    });
    await setDoc(doc(db, 'posts/enc/votos/beto'), { uid: 'beto', opcion: 1 });
    await setDoc(doc(db, 'posts/enc/encuesta/resultado'), { votos: [0, 1] });
  }));

  test('publicar con 2 y con 4 opciones', async () => {
    await assertSucceeds(publicar(buena));
    await assertSucceeds(deleteDoc(doc(como('ana'), 'posts/nueva')));
    await assertSucceeds(publicar({ opciones: ['a', 'b', 'c', 'd'], dias: 7 }));
  });
  test('una publicación sin encuesta sigue igual', () => assertSucceeds(setDoc(doc(como('ana'), 'posts/nueva'), {
    authorId: 'ana', authorName: 'ana', authorHandle: 'ana', text: 'hola', likeCount: 0, createdAt: serverTimestamp(),
  })));
  test('opciones o duración no válidas', async () => {
    await assertFails(publicar({ opciones: ['a'], dias: 1 }));
    await assertFails(publicar({ opciones: ['a', 'b', 'c', 'd', 'e'], dias: 1 }));
    await assertFails(publicar({ opciones: ['a', ''], dias: 1 }));
    await assertFails(publicar({ opciones: ['a', 'b', 7], dias: 1 }));
    await assertFails(publicar({ opciones: ['a', 'b'.repeat(51)], dias: 1 }));
    await assertFails(publicar({ opciones: ['a', 'b'], dias: 30 }));
    await assertFails(publicar({ ...buena, votos: [99, 0] }));
  });
  test('hace falta pregunta y la hora del servidor', async () => {
    await assertFails(publicar(buena, { text: '' }));
    await assertFails(publicar(buena, { createdAt: fijo }));
  });
  test('no se puede cambiar ni quitar la encuesta, ni la pregunta', async () => {
    const ref = doc(como('ana'), 'posts/enc');
    await assertFails(updateDoc(ref, { 'encuesta.dias': 7 }));
    await assertFails(updateDoc(ref, { encuesta: deleteField() }));
    await assertFails(editar(como('ana'), 'posts/enc', 'otra pregunta'));
    await assertFails(updateDoc(doc(como('ana'), 'posts/p1'), { text: 'x', editedAt: serverTimestamp(), encuesta: buena }));
  });
  test('cada uno lee solo su voto; ni el autor ni @zurdo ven los demás', async () => {
    await assertSucceeds(getDoc(doc(como('beto'), 'posts/enc/votos/beto')));
    await assertSucceeds(getDoc(doc(como('ana'), 'posts/enc/votos/ana')));
    for (const uid of ['ana', 'zurdo']) {
      await assertFails(getDoc(doc(como(uid), 'posts/enc/votos/beto')));
      await assertFails(getDocs(collection(como(uid), 'posts/enc/votos')));
    }
    await assertFails(getDocs(collection(como('beto'), 'posts/enc/votos')));
    await assertFails(getDocs(collectionGroup(como('ana'), 'votos')));
  });
  test('nadie vota ni toca el recuento desde la app', async () => {
    await assertFails(setDoc(doc(como('ana'), 'posts/enc/votos/ana'), { uid: 'ana', opcion: 0 }));
    await assertFails(setDoc(doc(como('beto'), 'posts/enc/votos/beto'), { uid: 'beto', opcion: 0 }));
    await assertFails(deleteDoc(doc(como('beto'), 'posts/enc/votos/beto')));
    await assertFails(setDoc(doc(como('ana'), 'posts/enc/encuesta/resultado'), { votos: [50, 0] }));
    await assertSucceeds(getDoc(doc(como('ana'), 'posts/enc/encuesta/resultado')));
  });
  test('«me gusta» y borrar siguen funcionando con encuesta', async () => {
    const db = como('beto');
    const b = writeBatch(db);
    b.set(doc(db, 'posts/enc/likes/beto'), {});
    b.update(doc(db, 'posts/enc'), { likeCount: increment(1) });
    await assertSucceeds(b.commit());
    await assertSucceeds(deleteDoc(doc(como('ana'), 'posts/enc')));
  });
});

describe('Insignias', () => {
  const perfil = (uid, extra = {}) => setDoc(doc(como(uid), 'users', uid), {
    name: uid, handle: uid, bio: '', followers: 0, following: 0, createdAt: serverTimestamp(), ...extra,
  });
  test('registrarse sigue funcionando, pero sin darse insignias', async () => {
    await assertFails(perfil('nueva', { insignias: ['pionero'] }));
    await assertFails(perfil('nueva', { nuevoHasta: fijo }));
    await assertSucceeds(perfil('nueva'));
  });
  test('nadie se da ni da insignias, tampoco @zurdo desde la app', async () => {
    for (const uid of ['ana', 'beto', 'zurdo']) {
      await assertFails(updateDoc(doc(como(uid), 'users/ana'), { insignias: ['colaborador'] }));
      await assertFails(updateDoc(doc(como(uid), 'users/ana'), { nuevoHasta: fijo }));
    }
    await assertFails(updateDoc(doc(como('ana'), 'users/ana'), { bio: 'x', insignias: ['popular'] }));
  });
  test('ocultarlas: solo cada uno las suyas, y solo sí o no', async () => {
    await assertSucceeds(updateDoc(doc(como('ana'), 'users/ana'), { ocultarInsignias: true }));
    await assertSucceeds(updateDoc(doc(como('ana'), 'users/ana'), { ocultarInsignias: false }));
    await assertFails(updateDoc(doc(como('ana'), 'users/ana'), { ocultarInsignias: 'sí' }));
    await assertFails(updateDoc(doc(como('beto'), 'users/ana'), { ocultarInsignias: true }));
  });
  test('con insignias se sigue editando el perfil', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      updateDoc(doc(ctx.firestore(), 'users/ana'), { insignias: ['pionero'], nuevoHasta: fijo }));
    await assertSucceeds(updateDoc(doc(como('ana'), 'users/ana'), { name: 'Ana', bio: 'hola' }));
  });
  test('el registro de pioneros no se lee ni se escribe', async () => {
    await assertFails(getDoc(doc(como('zurdo'), 'sistema/pioneros')));
    await assertFails(setDoc(doc(como('zurdo'), 'sistema/pioneros'), { listo: true }));
  });
});

describe('Editar comentarios y respuestas', () => {
  test('el autor edita su comentario', () =>
    assertSucceeds(editar(como('ana'), 'posts/p1/comments/c1', 'comentario editado')));
  test('el autor edita su respuesta', () =>
    assertSucceeds(editar(como('ana'), 'posts/p1/comments/r1', 'respuesta editada')));
  test('otra persona no puede editar', () =>
    assertFails(editar(como('beto'), 'posts/p1/comments/c1', 'jaja')));
  test('no puede quedar vacío ni pasar de 280', async () => {
    await assertFails(editar(como('ana'), 'posts/p1/comments/c1', ''));
    await assertFails(editar(como('ana'), 'posts/p1/comments/c1', 'a'.repeat(281)));
  });
  test('no se puede tocar nada más', () =>
    assertFails(updateDoc(doc(como('ana'), 'posts/p1/comments/r1'), {
      text: 'x', editedAt: serverTimestamp(), parentId: 'otro',
    })));
  test('editedAt tiene que ser la hora del servidor', () =>
    assertFails(editar(como('ana'), 'posts/p1/comments/c1', 'x', fijo)));
  test('los «me gusta» en comentarios siguen funcionando', async () => {
    const db = como('beto');
    const b = writeBatch(db);
    b.set(doc(db, 'posts/p1/comments/c1/likes/beto'), {});
    b.update(doc(db, 'posts/p1/comments/c1'), { likeCount: increment(1) });
    await assertSucceeds(b.commit());
  });
});

describe('Eliminar mensajes para todos', () => {
  const eliminado = (extra = {}) => ({
    from: 'ana', createdAt: antiguo, text: ELIMINADO, eliminado: true, eliminadoEn: serverTimestamp(), ...extra,
  });

  test('el remitente lo elimina y actualiza la vista previa', async () => {
    const db = como('ana');
    const b = writeBatch(db);
    b.set(doc(db, 'chats/ana_beto/messages/m1'), eliminado());
    b.update(doc(db, 'chats/ana_beto'), { lastText: ELIMINADO, lastMessageId: 'm1' });
    await assertSucceeds(b.commit());
  });
  test('la otra persona no puede eliminarlo', () =>
    assertFails(setDoc(doc(como('beto'), 'chats/ana_beto/messages/m1'), eliminado())));
  test('nadie puede eliminar mensajes ajenos aunque se haga pasar por el remitente', () =>
    assertFails(setDoc(doc(como('ana'), 'chats/ana_beto/messages/m2'), eliminado({ from: 'beto' }))));
  test('no puede poner otro texto', () =>
    assertFails(setDoc(doc(como('ana'), 'chats/ana_beto/messages/m1'), eliminado({ text: 'cambiado' }))));
  test('no puede dejar la foto', () =>
    assertFails(setDoc(doc(como('ana'), 'chats/ana_beto/messages/m1'), eliminado({ imageUrl: fotoUrl }))));
  test('no puede cambiar la fecha', () =>
    assertFails(setDoc(doc(como('ana'), 'chats/ana_beto/messages/m1'), eliminado({ createdAt: fijo }))));
  test('no puede editar el texto sin eliminarlo', () =>
    assertFails(updateDoc(doc(como('ana'), 'chats/ana_beto/messages/m1'), { text: 'editado' })));
  test('eliminadoEn tiene que ser la hora del servidor', () =>
    assertFails(setDoc(doc(como('ana'), 'chats/ana_beto/messages/m1'), eliminado({ eliminadoEn: fijo }))));
  test('un mensaje eliminado ya no se puede tocar', async () => {
    await assertSucceeds(setDoc(doc(como('ana'), 'chats/ana_beto/messages/m1'), eliminado()));
    await assertFails(setDoc(doc(como('ana'), 'chats/ana_beto/messages/m1'), eliminado()));
  });
  test('«Mensaje eliminado» en la vista previa solo si se elimina en la misma operación', async () => {
    // Sin eliminar el mensaje, no.
    await assertFails(updateDoc(doc(como('ana'), 'chats/ana_beto'), { lastText: ELIMINADO, lastMessageId: 'm1' }));
    // beto no envió el último mensaje.
    const dbBeto = como('beto');
    const b = writeBatch(dbBeto);
    b.set(doc(dbBeto, 'chats/ana_beto/messages/m2'), eliminado({ from: 'beto' }));
    b.update(doc(dbBeto, 'chats/ana_beto'), { lastText: ELIMINADO, lastMessageId: 'm2' });
    await assertFails(b.commit());
    // Ya no os seguís: solo vale la rama de eliminar, y no admite otro texto.
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'users/beto/following/ana')));
    await assertFails(updateDoc(doc(como('ana'), 'chats/ana_beto'), { lastText: 'otra cosa' }));
    const db = como('ana');
    const c = writeBatch(db);
    c.set(doc(db, 'chats/ana_beto/messages/m1'), eliminado());
    c.update(doc(db, 'chats/ana_beto'), { lastText: 'otra cosa', lastMessageId: 'm1' });
    await assertFails(c.commit());
  });
  test('si el chat sabe cuál es el último mensaje, solo ese cambia la vista previa', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, 'chats/ana_beto/messages/m3'), { from: 'ana', text: 'último', createdAt: fijo });
      await updateDoc(doc(db, 'chats/ana_beto'), { lastText: 'último', lastMessageId: 'm3' });
    });
    const db = como('ana');
    const b = writeBatch(db);
    b.set(doc(db, 'chats/ana_beto/messages/m1'), eliminado());
    b.update(doc(db, 'chats/ana_beto'), { lastText: ELIMINADO, lastMessageId: 'm1' });
    await assertFails(b.commit());
    // Sin tocar la vista previa, el mensaje sí se elimina.
    await assertSucceeds(setDoc(doc(db, 'chats/ana_beto/messages/m1'), eliminado()));
    const c = writeBatch(db);
    c.set(doc(db, 'chats/ana_beto/messages/m3'), eliminado({ createdAt: fijo }));
    c.update(doc(db, 'chats/ana_beto'), { lastText: ELIMINADO });
    await assertSucceeds(c.commit());
  });
  test('se puede eliminar aunque ya no os sigáis', async () => {
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'users/beto/following/ana')));
    await assertSucceeds(setDoc(doc(como('ana'), 'chats/ana_beto/messages/m1'), eliminado()));
  });
  test('los mensajes antiguos se siguen leyendo y enviando', async () => {
    await assertSucceeds(getDoc(doc(como('beto'), 'chats/ana_beto/messages/m1')));
    await assertSucceeds(setDoc(doc(como('beto'), 'chats/ana_beto/messages/m3'), {
      from: 'beto', text: 'nuevo', createdAt: serverTimestamp(),
    }));
  });
});

describe('Vista previa de los chats (lastText)', () => {
  // Lo que hace la app 1.11.0: crea el mensaje y la vista previa en la misma operación.
  const enviar = (uid, id, msg, previa, { crear = false } = {}) => {
    const db = como(uid);
    const b = writeBatch(db);
    b.set(doc(db, `chats/ana_beto/messages/${id}`), { from: uid, createdAt: serverTimestamp(), ...msg });
    const resumen = { lastFrom: uid, lastAt: serverTimestamp(), lastMessageId: id, ...previa };
    if (crear) b.set(doc(db, 'chats/ana_beto'), { members: ['ana', 'beto'], readAt: { [uid]: serverTimestamp() }, ...resumen });
    else b.update(doc(db, 'chats/ana_beto'), { ...resumen, [`readAt.${uid}`]: serverTimestamp() });
    return b.commit();
  };
  // Lo que hacen las versiones 1.3.0 a 1.10.3: sin lastMessageId.
  const enviarAntigua = (uid, id, texto, { crear = false } = {}) => {
    const db = como(uid);
    const b = writeBatch(db);
    const resumen = { lastText: texto, lastFrom: uid, lastAt: serverTimestamp() };
    if (crear) b.set(doc(db, 'chats/ana_beto'), { members: ['ana', 'beto'], readAt: { [uid]: serverTimestamp() }, ...resumen });
    else b.update(doc(db, 'chats/ana_beto'), { ...resumen, [`readAt.${uid}`]: serverTimestamp() });
    b.set(doc(db, `chats/ana_beto/messages/${id}`), { from: uid, text: texto, createdAt: serverTimestamp() });
    return b.commit();
  };
  const largo = 'a'.repeat(150);

  test('mensaje de texto', () => assertSucceeds(enviar('beto', 'n1', { text: 'hola' }, { lastText: 'hola' })));
  test('foto con texto y foto sola', async () => {
    await assertSucceeds(enviar('beto', 'n1', { text: 'mira', imageUrl: fotoUrl }, { lastText: '📷 mira' }));
    await assertSucceeds(enviar('ana', 'n2', { text: '📷 Foto', imageUrl: fotoUrl }, { lastText: '📷 Foto' }));
  });
  test('texto largo recortado a 97 + «...», sin partir un emoji', async () => {
    await assertSucceeds(enviar('beto', 'n1', { text: largo }, { lastText: 'a'.repeat(97) + '...' }));
    const conEmoji = 'a'.repeat(96) + '😀' + 'b'.repeat(20); // el emoji ocupa las posiciones 96 y 97
    await assertSucceeds(enviar('ana', 'n2', { text: conEmoji }, { lastText: 'a'.repeat(96) + '...' }));
  });
  test('crear el chat con el primer mensaje', async () => {
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'chats/ana_beto')));
    await assertSucceeds(enviar('ana', 'n1', { text: 'hola' }, { lastText: 'hola' }, { crear: true }));
  });
  test('crear el chat con una vista previa falsa falla', async () => {
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'chats/ana_beto')));
    await assertFails(enviar('ana', 'n1', { text: 'hola' }, { lastText: 'adiós' }, { crear: true }));
  });
  test('la vista previa no puede ser otro texto', async () => {
    await assertFails(enviar('beto', 'n1', { text: 'hola' }, { lastText: 'te debo 100 €' }));
    await assertFails(enviar('beto', 'n1', { text: largo }, { lastText: 'a'.repeat(50) + '...' }));
    await assertFails(enviar('beto', 'n1', { text: 'hola' }, { lastText: '📷 hola' })); // no lleva foto
  });
  test('tiene que nombrar un mensaje mío creado en esta operación', async () => {
    // Un mensaje que ya existía.
    await assertFails(updateDoc(doc(como('beto'), 'chats/ana_beto'), {
      lastText: 'qué tal', lastFrom: 'beto', lastAt: serverTimestamp(), lastMessageId: 'm2',
    }));
    // Un mensaje que no existe.
    await assertFails(updateDoc(doc(como('beto'), 'chats/ana_beto'), {
      lastText: 'hola', lastFrom: 'beto', lastAt: serverTimestamp(), lastMessageId: 'nada',
    }));
  });
  test('la hora de la vista previa es la del servidor', () =>
    assertFails(enviar('beto', 'n1', { text: 'hola' }, { lastText: 'hola', lastAt: fijo })));
  test('ya no se puede cambiar la vista previa sin enviar nada (app nueva)', async () => {
    await assertFails(updateDoc(doc(como('ana'), 'chats/ana_beto'), { lastText: 'falso', lastMessageId: 'm1' }));
    await assertFails(updateDoc(doc(como('ana'), 'chats/ana_beto'), { lastMessageId: 'm2' }));
  });
  test('marcar como leído sigue funcionando', () =>
    assertSucceeds(updateDoc(doc(como('beto'), 'chats/ana_beto'), { 'readAt.beto': serverTimestamp() })));

  test('las versiones 1.3.0 a 1.10.3 siguen enviando mensajes', async () => {
    await assertSucceeds(enviarAntigua('beto', 'v1', 'desde la app antigua'));
    // También a un chat que ya tiene lastMessageId de la app nueva.
    await assertSucceeds(enviar('ana', 'n1', { text: 'desde la nueva' }, { lastText: 'desde la nueva' }));
    await assertSucceeds(enviarAntigua('beto', 'v2', 'otra vez desde la antigua'));
  });
  test('las versiones antiguas siguen creando chats', async () => {
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'chats/ana_beto')));
    await assertSucceeds(enviarAntigua('ana', 'v1', 'hola', { crear: true }));
  });
  test('formato antiguo: sin seguirse no se puede, y la hora es la del servidor', async () => {
    const db = como('ana');
    await assertFails(updateDoc(doc(db, 'chats/ana_beto'), { lastText: 'x', lastFrom: 'ana', lastAt: fijo }));
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'users/beto/following/ana')));
    await assertFails(updateDoc(doc(db, 'chats/ana_beto'), { lastText: 'x', lastFrom: 'ana', lastAt: serverTimestamp() }));
  });
});

// Las mismas dos consultas que contarPublicaciones en zurdo_service.dart.
test('número de publicaciones del perfil: propias y citas, no lo compartido sin texto', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const quote = { postId: 'x', authorId: 'ana', authorHandle: 'ana', text: '' };
    const posts = {
      texto: { text: 'hola' }, foto: { text: '', imageUrls: [fotoUrl] }, cita: { text: 'mira', quote },
      compartida: { text: '', quote }, comentario: { text: '', quote: { ...quote, commentId: 'c' } },
    };
    for (const [id, p] of Object.entries(posts)) await setDoc(doc(ctx.firestore(), 'posts', `n_${id}`), { authorId: 'nadia', ...p });
  });
  const suyas = query(collection(como('beto'), 'posts'), where('authorId', '==', 'nadia'));
  const n = async (q) => (await assertSucceeds(getCountFromServer(q))).data().count;
  assert.equal(await n(suyas), 5);
  assert.equal(await n(query(suyas, where('text', '==', ''), where('quote.postId', '>', ''))), 2);
});
