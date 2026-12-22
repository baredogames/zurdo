// Pruebas de firestore.rules para «Editar» (publicaciones, citas, comentarios y
// respuestas) y «Eliminar para todos» (mensajes privados), con dos cuentas: ana y beto.
// Se ejecutan en el emulador:  npm test  (desde esta carpeta).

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
  doc,
  getDoc,
  increment,
  serverTimestamp,
  setDoc,
  updateDoc,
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
  test('no se pueden cambiar las fotos', () =>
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
    b.update(doc(db, 'chats/ana_beto'), { lastText: ELIMINADO });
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
  test('solo quien envió el último mensaje pone «Mensaje eliminado» en la vista previa', async () => {
    await assertFails(updateDoc(doc(como('beto'), 'chats/ana_beto'), { lastText: ELIMINADO }));
    await assertFails(updateDoc(doc(como('ana'), 'chats/ana_beto'), { lastText: ELIMINADO, lastFrom: 'beto' }));
    // Ya no os seguís: la regla de «mensaje nuevo» no vale; solo queda la de eliminar.
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'users/beto/following/ana')));
    await assertFails(updateDoc(doc(como('ana'), 'chats/ana_beto'), { lastText: 'otra cosa' }));
    await assertSucceeds(updateDoc(doc(como('ana'), 'chats/ana_beto'), { lastText: ELIMINADO }));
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
