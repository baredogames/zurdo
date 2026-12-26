// Cloud Functions de las encuestas: votarEncuesta, borrarEncuesta y borrarVotosDeCuenta
// (emulador de Auth, Firestore y Functions). Se ejecuta con:  npm run test:funciones

import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { Timestamp, deleteDoc, doc, getDoc, setDoc } from 'firebase/firestore';

const FUNCIONES = 'http://127.0.0.1:5001/demo-zurdo/europe-southwest1';
const DIA = 24 * 60 * 60 * 1000;
let env;

before(async () => {
  env = await initializeTestEnvironment({ projectId: 'demo-zurdo', firestore: { host: '127.0.0.1', port: 8080 } });
});
after(() => env.cleanup());

const sinReglas = async (f) => {
  let r;
  await env.withSecurityRulesDisabled(async (ctx) => { r = await f(ctx.firestore()); });
  return r;
};
const leer = (ruta) => sinReglas(async (db) => (await getDoc(doc(db, ruta))).data());
const escribir = (ruta, datos) => sinReglas((db) => setDoc(doc(db, ruta), datos));

const encuesta = (id, hace = 0, dias = 1) => escribir(`posts/${id}`, {
  authorId: 'ana', authorHandle: 'ana', text: '¿Café o té?', likeCount: 0,
  createdAt: Timestamp.fromMillis(Date.now() - hace), encuesta: { opciones: ['Café', 'Té', 'Nada'], dias },
});

/** Llama a la función como `uid` (el emulador acepta tokens sin firmar). */
async function votar(uid, postId, opcion, token = {}) {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const ahora = Math.floor(Date.now() / 1000);
  const jwt = `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: 'https://securetoken.google.com/demo-zurdo', aud: 'demo-zurdo', sub: uid, user_id: uid,
    iat: ahora, exp: ahora + 3600, auth_time: ahora,
    email_verified: true, firebase: { sign_in_provider: 'password' }, ...token,
  })}.`;
  const r = await fetch(`${FUNCIONES}/votarEncuesta`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(uid && { Authorization: `Bearer ${jwt}` }) },
    body: JSON.stringify({ data: { postId, opcion } }),
  });
  const { result, error } = await r.json();
  return error ? error.status : result.votos;
}
async function esperarBorrado(ruta) {
  for (let i = 0; i < 60; i++) {
    if (!(await leer(ruta))) return;
    await new Promise((r) => setTimeout(r, 250));
  }
  assert.fail(`${ruta} no se borró`);
}

test('votar suma en el recuento y guarda el voto', async () => {
  await encuesta('e1');
  assert.deepEqual(await votar('ana', 'e1', 1), [0, 1, 0]);
  assert.deepEqual(await votar('beto', 'e1', 0), [1, 1, 0]);
  assert.deepEqual(await leer('posts/e1/encuesta/resultado'), { votos: [1, 1, 0] });
  assert.deepEqual(await leer('posts/e1/votos/beto'), { uid: 'beto', opcion: 0 });
});

test('no se puede votar dos veces ni cambiar el voto', async () => {
  await encuesta('e2');
  await votar('ana', 'e2', 1);
  assert.equal(await votar('ana', 'e2', 0), 'ALREADY_EXISTS');
  assert.deepEqual((await leer('posts/e2/encuesta/resultado')).votos, [0, 1, 0]);
});

test('votos a la vez: el mismo cuenta una vez y no se pierde ninguno', async () => {
  await encuesta('e3');
  const r = await Promise.all([
    ...[1, 1, 2].map((o) => votar('ana', 'e3', o)),
    ...['b', 'c', 'd', 'e'].map((u) => votar(u, 'e3', 0)),
  ]);
  assert.equal(r.filter((x) => x === 'ALREADY_EXISTS').length, 2);
  const { votos } = await leer('posts/e3/encuesta/resultado');
  assert.equal(votos[0], 4);
  assert.equal(votos[1] + votos[2], 1);
});

test('fuera de plazo se rechaza', async () => {
  await encuesta('e4', DIA + 1000);
  assert.equal(await votar('ana', 'e4', 0), 'DEADLINE_EXCEEDED');
  await encuesta('e5', 2 * DIA, 3);
  assert.deepEqual(await votar('ana', 'e5', 0), [1, 0, 0]);
  assert.equal(await leer('posts/e4/votos/ana'), undefined);
});

test('peticiones no válidas', async () => {
  await encuesta('e6');
  await escribir('posts/normal', { authorId: 'ana', text: 'hola' });
  for (const o of [3, -1, 0.5, '0', null]) assert.equal(await votar('ana', 'e6', o), 'INVALID_ARGUMENT');
  assert.equal(await votar('ana', 'normal', 0), 'NOT_FOUND');
  assert.equal(await votar('ana', 'noexiste', 0), 'NOT_FOUND');
  assert.equal(await votar('ana', 'e6/votos/x', 0), 'INVALID_ARGUMENT');
  assert.equal(await votar('', 'e6', 0), 'UNAUTHENTICATED');
});

test('sin correo verificado solo votan las cuentas antiguas', async () => {
  await encuesta('e7');
  await escribir('users/vieja', { createdAt: Timestamp.fromDate(new Date('2026-12-01')) });
  await escribir('users/nueva', { createdAt: Timestamp.fromDate(new Date('2026-12-20')) });
  const sin = { email_verified: false };
  assert.equal(await votar('nueva', 'e7', 0, sin), 'PERMISSION_DENIED');
  assert.deepEqual(await votar('vieja', 'e7', 0, sin), [1, 0, 0]);
});

test('al borrar la publicación se borran los votos y el recuento', async () => {
  await encuesta('e8');
  await votar('ana', 'e8', 0);
  await votar('beto', 'e8', 1);
  await sinReglas((db) => deleteDoc(doc(db, 'posts/e8')));
  await Promise.all(['votos/ana', 'votos/beto', 'encuesta/resultado'].map((r) => esperarBorrado(`posts/e8/${r}`)));
});

test('al eliminar la cuenta se borra su voto, no el recuento ni los demás', async () => {
  const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
  const pedir = async (ruta, body) => (await fetch(`${auth}/${ruta}`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer owner' }, body: JSON.stringify(body),
  })).json();
  const { localId } = await pedir('accounts:signUp?key=x', { email: 'fin@ejemplo.es', password: 'secreto1' });
  await encuesta('e9');
  await votar(localId, 'e9', 0);
  await votar('beto', 'e9', 0);
  await pedir('projects/demo-zurdo/accounts:delete', { localId });
  await esperarBorrado(`posts/e9/votos/${localId}`);
  assert.deepEqual((await leer('posts/e9/encuesta/resultado')).votos, [2, 0, 0]);
  assert.ok(await leer('posts/e9/votos/beto'));
});
