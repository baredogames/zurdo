// Prueba de las Cloud Functions copiasAlEditarPost, copiasAlEditarComentario y las de la
// vista previa de los chats en el emulador (Firestore + Functions). Se ejecuta con:  npm run test:funciones

import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { Timestamp, doc, getDoc, onSnapshot, serverTimestamp, setDoc, updateDoc, writeBatch } from 'firebase/firestore';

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

// ── Vista previa de los chats ──────────────────────────────────────────────

const foto = 'https://firebasestorage.googleapis.com/v0/b/x/o/f';
const en = (ms) => Timestamp.fromMillis(Date.UTC(2026, 11, 20, 10) + ms);

/**
 * Prepara el chat `id`, aplica `escribir(db)` y cuenta cuántas versiones distintas
 * de la vista previa (lastText, lastFrom, lastMessageId) se ven durante `ms`. Devuelve el chat final y ese número (sin la inicial).
 */
async function observarChat(id, inicial, escribir, ms = 5000) {
  let cambios = 0;
  let final;
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const ref = doc(db, 'chats', id);
    await setDoc(ref, { members: ['ana', 'beto'], readAt: {}, lastAt: antiguo, ...inicial });
    await new Promise((r) => setTimeout(r, 1500)); // que pase la ejecución por crear el chat
    let previo;
    const parar = onSnapshot(ref, (s) => {
      if (s.metadata.hasPendingWrites) return; // solo lo que confirma el servidor
      const { lastText, lastFrom, lastMessageId } = s.data() ?? {};
      const d = JSON.stringify([lastText, lastFrom, lastMessageId]);
      if (previo !== undefined && d !== previo) cambios++;
      previo = d;
    });
    await new Promise((r) => setTimeout(r, 300));
    await escribir(db, ref);
    await new Promise((r) => setTimeout(r, ms));
    parar();
    final = (await getDoc(ref)).data();
  });
  return { final, cambios };
}
const mensaje = (db, chat, mid, datos) => setDoc(doc(db, `chats/${chat}/messages/${mid}`), datos);

test('vista previa correcta (app nueva): la función no escribe nada', async () => {
  const { final, cambios } = await observarChat('c_nueva', { lastText: '', lastFrom: 'ana' }, async (db, ref) => {
    const b = writeBatch(db);
    b.set(doc(db, 'chats/c_nueva/messages/m1'), { from: 'beto', text: 'hola', createdAt: en(0) });
    b.update(ref, { lastText: 'hola', lastFrom: 'beto', lastMessageId: 'm1', lastAt: serverTimestamp() });
    await b.commit();
  });
  assert.equal(final.lastText, 'hola');
  assert.equal(cambios, 1, 'solo el cambio del propio envío');
});

test('formato antiguo: completa lastMessageId una vez y no entra en bucle', async () => {
  const { final, cambios } = await observarChat('c_antigua', { lastText: '', lastFrom: 'ana' }, async (db, ref) => {
    const b = writeBatch(db);
    b.update(ref, { lastText: '📷 Foto', lastFrom: 'beto', lastAt: serverTimestamp() });
    b.set(doc(db, 'chats/c_antigua/messages/m1'), { from: 'beto', text: '📷 Foto', imageUrl: foto, createdAt: en(0) });
    await b.commit();
  });
  assert.deepEqual([final.lastText, final.lastFrom, final.lastMessageId], ['📷 Foto', 'beto', 'm1']);
  assert.equal(cambios, 2, 'el envío y una sola corrección');
});

test('vista previa falsa sin enviar nada (formato antiguo): se corrige', async () => {
  const { final, cambios } = await observarChat('c_falsa', {}, async (db, ref) => {
    await mensaje(db, 'c_falsa', 'm1', { from: 'ana', text: 'mira', imageUrl: foto, createdAt: en(0) });
    await new Promise((r) => setTimeout(r, 2500));
    await updateDoc(ref, { lastText: 'te debo 100 €', lastFrom: 'ana', lastAt: serverTimestamp() });
  });
  assert.deepEqual([final.lastText, final.lastFrom, final.lastMessageId], ['📷 mira', 'ana', 'm1']);
  assert.ok(cambios <= 3, `demasiadas escrituras: ${cambios}`);
});

test('mensaje eliminado: la vista previa dice «Mensaje eliminado»', async () => {
  const { final } = await observarChat('c_elim', {}, async (db) => {
    await mensaje(db, 'c_elim', 'm1', { from: 'beto', text: 'antes', createdAt: en(0) });
    await mensaje(db, 'c_elim', 'm2', { from: 'ana', text: 'secreto', imageUrl: foto, createdAt: en(1000) });
    await new Promise((r) => setTimeout(r, 2500));
    // La app solo actualiza el mensaje (p. ej. el chat apuntaba a otro): lo arregla la función.
    await mensaje(db, 'c_elim', 'm2', {
      from: 'ana', text: 'Mensaje eliminado', createdAt: en(1000), eliminado: true, eliminadoEn: serverTimestamp(),
    });
  });
  assert.deepEqual([final.lastText, final.lastFrom, final.lastMessageId], ['Mensaje eliminado', 'ana', 'm2']);
});

test('dos mensajes casi a la vez: gana el más reciente', async () => {
  const { final } = await observarChat('c_vez', {}, async (db, ref) => {
    // Las dos vistas previas llegan en orden contrario: la del primero pisa la del segundo.
    await Promise.all([
      mensaje(db, 'c_vez', 'm1', { from: 'ana', text: 'primero', createdAt: en(0) }),
      mensaje(db, 'c_vez', 'm2', { from: 'beto', text: 'segundo', createdAt: en(5) }),
    ]);
    await updateDoc(ref, { lastText: 'segundo', lastFrom: 'beto', lastMessageId: 'm2' });
    await updateDoc(ref, { lastText: 'primero', lastFrom: 'ana', lastMessageId: 'm1' });
  });
  assert.deepEqual([final.lastText, final.lastFrom, final.lastMessageId], ['segundo', 'beto', 'm2']);
});

test('texto largo con emoji: mismo recorte que la app y que las reglas', async () => {
  const texto = 'a'.repeat(96) + '😀' + 'b'.repeat(20);
  const { final } = await observarChat('c_largo', {}, (db) =>
    mensaje(db, 'c_largo', 'm1', { from: 'ana', text: texto, createdAt: en(0) }));
  assert.equal(final.lastText, 'a'.repeat(96) + '...');
});
