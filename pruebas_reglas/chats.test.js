// Cloud Functions de la vista previa de los chats (emulador de Firestore y Functions).
// Se ejecuta con:  npm run test:funciones

import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { Timestamp, doc, getDoc, onSnapshot, serverTimestamp, setDoc, updateDoc, writeBatch } from 'firebase/firestore';

const antiguo = Timestamp.fromDate(new Date('2026-12-01T10:00:00Z'));
let env;

before(async () => {
  env = await initializeTestEnvironment({ projectId: 'demo-zurdo', firestore: { host: '127.0.0.1', port: 8080 } });
});
after(() => env.cleanup());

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
