// Prueba de las Cloud Functions copiasAlEditarPost y copiasAlEditarComentario en el
// emulador. Las de fotos están en fotos.test.js y las de los chats en chats.test.js: cada
// archivo usa sus propios documentos y van uno tras otro. Se ejecutan con:  npm run test:funciones

import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { Timestamp, doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';

const antiguo = Timestamp.fromDate(new Date('2026-12-01T10:00:00Z'));
let env;

/** Lee un documento sin reglas (el contexto solo vale dentro del callback). */
async function leer(ruta) {
  let datos;
  await env.withSecurityRulesDisabled(async (ctx) => {
    datos = (await getDoc(doc(ctx.firestore(), ruta))).data();
  });
  return datos;
}

before(async () => {
  env = await initializeTestEnvironment({ projectId: 'demo-zurdo', firestore: { host: '127.0.0.1', port: 8080 } });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const post = (id, extra) => setDoc(doc(db, 'posts', id), {
      authorId: 'ana', authorName: 'ana', authorHandle: 'ana', text: 'original', likeCount: 0, createdAt: antiguo, ...extra,
    });
    await post('orig', {});
    await setDoc(doc(db, 'posts/orig/comments/c1'), {
      authorId: 'ana', authorName: 'ana', authorHandle: 'ana', text: 'comentario original', createdAt: antiguo, likeCount: 0,
    });
    // Beto cita la publicación (con texto), la comparte sin texto y cita el comentario.
    const cita = (id, text, quote) => setDoc(doc(db, 'posts', id), {
      authorId: 'beto', authorName: 'beto', authorHandle: 'beto', text, likeCount: 0, createdAt: antiguo, quote,
    });
    await cita('citaConTexto', 'mi opinión', { postId: 'orig', authorId: 'ana', authorHandle: 'ana', text: 'original' });
    await cita('compartido', '', { postId: 'orig', authorId: 'ana', authorHandle: 'ana', text: 'original' });
    await cita('citaComentario', '', { postId: 'orig', commentId: 'c1', authorId: 'ana', authorHandle: 'ana', text: 'comentario original' });
    // Avisos que recibió ana.
    const aviso = (id, datos) => setDoc(doc(db, 'users/ana/notifications', id), { read: false, createdAt: antiguo, ...datos });
    await aviso('n1', { type: 'repost', fromId: 'beto', postId: 'compartido', text: 'original' });
    await aviso('n2', { type: 'repost', fromId: 'beto', postId: 'citaConTexto', text: 'mi opinión' });
    await aviso('n3', { type: 'repost', fromId: 'beto', postId: 'citaComentario', text: 'comentario original' });
    // Beto comentó en la publicación de ana; su aviso guarda el texto.
    await setDoc(doc(db, 'posts/orig/comments/c2'), {
      authorId: 'beto', authorName: 'beto', authorHandle: 'beto', text: 'buen post', createdAt: antiguo, likeCount: 0,
    });
    await aviso('n4', { type: 'comment', fromId: 'beto', postId: 'orig', text: 'buen post' });
    // Una denuncia de la publicación: no se toca.
    await setDoc(doc(db, 'reports/r1'), { postId: 'orig', text: 'original', reporterId: 'beto' });
  });
});
after(() => env.cleanup());

/** Espera a que la Cloud Function haga su trabajo. */
async function esperar(ruta, campo, valor) {
  let d;
  for (let i = 0; i < 60; i++) {
    d = await leer(ruta);
    if (campo.split('.').reduce((o, k) => o?.[k], d) === valor) return;
    await new Promise((r) => setTimeout(r, 250));
  }
  assert.fail(`${ruta}.${campo} no llegó a «${valor}» (está en ${JSON.stringify(d)})`);
}

test('editar una publicación actualiza citas, compartidos y avisos (no las denuncias)', async () => {
  await env.withSecurityRulesDisabled((ctx) =>
    updateDoc(doc(ctx.firestore(), 'posts/orig'), { text: 'original editado', editedAt: Timestamp.now() }));
  await esperar('posts/citaConTexto', 'quote.text', 'original editado');
  await esperar('posts/compartido', 'quote.text', 'original editado');
  await esperar('users/ana/notifications/n1', 'text', 'original editado');
  // La cita del comentario y el texto propio de beto no cambian.
  assert.equal((await leer('posts/citaComentario')).quote.text, 'comentario original');
  assert.equal((await leer('posts/citaConTexto')).text, 'mi opinión');
  assert.equal((await leer('users/ana/notifications/n2')).text, 'mi opinión');
  assert.equal((await leer('reports/r1')).text, 'original');
});

test('editar una cita actualiza el aviso que recibió el autor original', async () => {
  await env.withSecurityRulesDisabled((ctx) =>
    updateDoc(doc(ctx.firestore(), 'posts/citaConTexto'), { text: 'opinión editada', editedAt: Timestamp.now() }));
  await esperar('users/ana/notifications/n2', 'text', 'opinión editada');
});

test('editar un comentario actualiza sus citas y su aviso', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await updateDoc(doc(ctx.firestore(), 'posts/orig/comments/c1'), { text: 'comentario editado', editedAt: Timestamp.now() });
    await updateDoc(doc(ctx.firestore(), 'posts/orig/comments/c2'), { text: 'muy buen post', editedAt: Timestamp.now() });
  });
  await esperar('posts/citaComentario', 'quote.text', 'comentario editado');
  await esperar('users/ana/notifications/n3', 'text', 'comentario editado');
  await esperar('users/ana/notifications/n4', 'text', 'muy buen post');
});

test('un «me gusta» no cambia nada ni provoca bucles', async () => {
  const antes = (await leer('posts/compartido')).quote.text;
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'posts/orig'), { likeCount: 1 }));
  await new Promise((r) => setTimeout(r, 3000));
  assert.equal((await leer('posts/compartido')).quote.text, antes);
  assert.equal((await leer('posts/orig')).likeCount, 1);
});
