// Cloud Function copiasAlEditarPost al cambiar las fotos de una publicación (emulador de
// Firestore, Functions y Storage). Se ejecuta con:  npm run test:funciones

import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { Timestamp, deleteField, doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';

const antiguo = Timestamp.fromDate(new Date('2026-12-01T10:00:00Z'));
let env;

before(async () => {
  env = await initializeTestEnvironment({ projectId: 'demo-zurdo', firestore: { host: '127.0.0.1', port: 8080 } });
});
after(() => env.cleanup());

/** Lee un documento sin reglas (el contexto solo vale dentro del callback). */
async function leer(ruta) {
  let datos;
  await env.withSecurityRulesDisabled(async (ctx) => {
    datos = (await getDoc(doc(ctx.firestore(), ruta))).data();
  });
  return datos;
}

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

// Bucket por defecto de las funciones en el emulador.
const BUCKET = JSON.parse(process.env.FIREBASE_CONFIG ?? '{}').storageBucket ?? 'demo-zurdo.appspot.com';
const STORAGE = `http://${process.env.FIREBASE_STORAGE_EMULATOR_HOST ?? '127.0.0.1:9199'}`;
const rutaFoto = (post, n) => encodeURIComponent(`posts/ana/${post}/${n}`);
const urlFoto = (post, n) => `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/${rutaFoto(post, n)}?alt=media&token=t`;
const admin = { Authorization: 'Bearer owner' };
async function subirFoto(post, n) {
  const r = await fetch(`${STORAGE}/v0/b/${BUCKET}/o?name=${rutaFoto(post, n)}`, {
    method: 'POST', headers: { ...admin, 'Content-Type': 'image/jpeg' }, body: 'foto',
  });
  assert.ok(r.ok, `subir foto: ${r.status}`);
}
const existeFoto = async (post, n) =>
  (await fetch(`${STORAGE}/v0/b/${BUCKET}/o/${rutaFoto(post, n)}`, { headers: admin })).ok;
async function esperarBorrada(post, n) {
  for (let i = 0; i < 60; i++) {
    if (!(await existeFoto(post, n))) return;
    await new Promise((r) => setTimeout(r, 250));
  }
  assert.fail(`${post}/${n} sigue en Storage`);
}
/** Publicación de ana con fotos y, si se pide, una cita de beto con la primera. */
async function postConFotos(id, fotos, { cita = false, otra } = {}) {
  await Promise.all(fotos.map((n) => subirFoto(id, n)));
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const base = { text: 'mira', likeCount: 0, createdAt: antiguo };
    await setDoc(doc(db, 'posts', id), { ...base, authorId: 'ana', authorHandle: 'ana', imageUrls: fotos.map((n) => urlFoto(id, n)) });
    if (cita) {
      await setDoc(doc(db, 'posts', `${id}_cita`), {
        ...base, authorId: 'beto', authorHandle: 'beto',
        quote: { postId: id, authorId: 'ana', authorHandle: 'ana', text: 'mira', imageUrl: urlFoto(id, fotos[0]) },
      });
    }
    if (otra) await setDoc(doc(db, 'posts', `${id}_otra`), { ...base, authorId: 'ana', authorHandle: 'ana', imageUrls: [urlFoto(id, otra)] });
  });
}
const cambiarFotos = (id, imageUrls) => env.withSecurityRulesDisabled((ctx) =>
  updateDoc(doc(ctx.firestore(), 'posts', id), { imageUrls, editedAt: Timestamp.now() }));

test('cambiar una foto: la cita enseña la nueva y la antigua se borra', async () => {
  await postConFotos('f1', ['0', '1'], { cita: true });
  await subirFoto('f1', '9_0');
  await cambiarFotos('f1', [urlFoto('f1', '9_0'), urlFoto('f1', '1')]);
  await esperar('posts/f1_cita', 'quote.imageUrl', urlFoto('f1', '9_0'));
  await esperarBorrada('f1', '0');
  assert.ok(await existeFoto('f1', '1'), 'la que sigue puesta no se borra');
  assert.ok(await existeFoto('f1', '9_0'));
});

test('quitar todas las fotos: desaparece de la cita y de Storage', async () => {
  await postConFotos('f2', ['0'], { cita: true });
  await cambiarFotos('f2', deleteField());
  await esperar('posts/f2_cita', 'quote.imageUrl', undefined);
  await esperarBorrada('f2', '0');
});

test('una foto que usa otra publicación no se borra', async () => {
  await postConFotos('f3', ['0', '1'], { otra: '0' });
  await cambiarFotos('f3', deleteField());
  await esperarBorrada('f3', '1'); // se revisa después de la 0
  assert.ok(await existeFoto('f3', '0'));
});

test('una URL ajena en la publicación nunca borra la foto de otro post', async () => {
  await postConFotos('f4', ['0']);
  await subirFoto('f4', '1');
  await subirFoto('ajeno', '0');
  await cambiarFotos('f4', [urlFoto('ajeno', '0'), urlFoto('f4', '1')]);
  await esperarBorrada('f4', '0');
  await cambiarFotos('f4', deleteField());
  await esperarBorrada('f4', '1');
  assert.ok(await existeFoto('ajeno', '0'));
});
