// Insignias: funciones insigniasAlRegistrarse, insigniasDiarias y darColaborador, y el
// script para los usuarios que ya existían (emulador de Auth, Firestore y Functions).
// Se ejecuta con:  npm run test:funciones

import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { Timestamp, doc, getDoc, setDoc, writeBatch } from 'firebase/firestore';

const DIA = 24 * 60 * 60 * 1000;
const AUTH = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const FUNCIONES = fileURLToPath(new URL('../functions', import.meta.url));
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
const usuario = (uid, extra = {}) =>
  escribir(`users/${uid}`, { name: uid, handle: uid, createdAt: Timestamp.fromMillis(Date.now() - 60 * DIA), ...extra });
const insignias = async (uid) => [...((await leer(`users/${uid}`))?.insignias ?? [])].sort();

const pedirAuth = async (ruta, body) => (await fetch(`${AUTH}/${ruta}`, {
  method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer owner' }, body: JSON.stringify(body),
})).json();
const cuenta = async (nombre) =>
  (await pedirAuth('accounts:signUp?key=x', { email: `${nombre}@ejemplo.es`, password: 'secreto1' })).localId;

/** [n] comentarios de [uid] y publicaciones con esos «me gusta» (suyos: con uno propio). */
async function actividad(uid, { comentarios = 0, posts = [], suyos = false }) {
  await sinReglas(async (db) => {
    const b = writeBatch(db);
    for (let i = 0; i < comentarios; i++) {
      b.set(doc(db, `posts/insig_base/comments/${uid}_${i}`), { authorId: uid, text: 'x', likeCount: 0 });
    }
    posts.forEach((likeCount, i) => {
      b.set(doc(db, `posts/insig_${uid}_${i}`), { authorId: uid, text: 'x', likeCount });
      if (suyos) b.set(doc(db, `posts/insig_${uid}_${i}/likes/${uid}`), {});
    });
    await b.commit();
  });
}

function node(...args) {
  const r = spawnSync(process.execPath, args, {
    cwd: FUNCIONES, encoding: 'utf8', timeout: 60000,
    env: {
      ...process.env, GCLOUD_PROJECT: 'demo-zurdo',
      FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080', FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099',
    },
  });
  assert.equal(r.status, 0, r.stdout + r.stderr);
  return r.stdout;
}
const script = (...args) => node('herramientas/asignar-insignias.js', '--proyecto', 'demo-zurdo', ...args);
const calculoDiario = () =>
  node('--input-type=module', '-e', "const m = await import('./index.js'); await m.insigniasDiarias.run({}); process.exit(0)");

async function esperar(f, mensaje) {
  for (let i = 0; i < 60; i++) {
    if (await f()) return;
    await new Promise((r) => setTimeout(r, 250));
  }
  assert.fail(mensaje);
}

test('antes del script, quien se registra es Nuevo pero no gasta plaza de Pionero', async () => {
  const uid = await cuenta('primera');
  await usuario(uid);
  await esperar(async () => (await leer(`users/${uid}`)).nuevoHasta, 'sin nuevoHasta');
  const dias = ((await leer(`users/${uid}`)).nuevoHasta.toMillis() - Date.now()) / DIA;
  assert.ok(dias > 13.9 && dias <= 14, `${dias} días`);
  assert.deepEqual(await insignias(uid), []);
});

test('el script en modo de prueba cuenta bien y no escribe nada', async () => {
  await usuario('charla');
  await usuario('casi');
  await usuario('fama');
  await usuario('autolike');
  await usuario('oficial', { official: true });
  await actividad('charla', { comentarios: 50 });
  await actividad('casi', { comentarios: 49, posts: [60, 39] });
  await actividad('fama', { posts: [70, 40] });
  await actividad('autolike', { posts: Array(20).fill(5).concat(1), suyos: true }); // 101, pero 21 son suyos
  const antes = await leer('users/charla');
  const salida = script();
  assert.match(salida, /MODO DE PRUEBA/);
  assert.match(salida, /@charla: pionero, conversador\n/);
  assert.match(salida, /@fama: pionero, popular\n/);
  assert.match(salida, /@casi: pionero\n/);
  assert.match(salida, /@autolike: pionero\n/);
  assert.doesNotMatch(salida, /@oficial/);
  assert.deepEqual(await leer('users/charla'), antes);
  assert.equal(await leer('sistema/pioneros'), undefined);
});

test('el script de verdad las asigna y se puede repetir', async () => {
  script('--escribir');
  assert.deepEqual(await insignias('charla'), ['conversador', 'pionero']);
  assert.deepEqual(await insignias('fama'), ['pionero', 'popular']);
  assert.deepEqual(await insignias('casi'), ['pionero']);
  assert.deepEqual(await insignias('autolike'), ['pionero']);
  assert.deepEqual(await insignias('oficial'), []);
  const registro = await leer('sistema/pioneros');
  assert.equal(registro.total, registro.uids.length);
  assert.match(script('--escribir'), / 0 con insignias nuevas/);
  assert.deepEqual(await leer('sistema/pioneros'), registro);
});

test('plazas de Pionero: la última es la última y no se consigue otra', async () => {
  const registro = await leer('sistema/pioneros');
  await escribir('sistema/pioneros', { ...registro, total: 499 });
  const ultima = await cuenta('ultima');
  await usuario(ultima);
  await esperar(async () => (await insignias(ultima)).includes('pionero'), 'la 500 no es Pionero');
  const tarde = await cuenta('tarde');
  await usuario(tarde);
  await esperar(async () => (await leer(`users/${tarde}`)).nuevoHasta, 'sin nuevoHasta');
  assert.deepEqual(await insignias(tarde), []);
  assert.equal((await leer('sistema/pioneros')).total, 500);
  // Al eliminar la cuenta su uid desaparece del registro y la plaza no se reparte otra vez.
  await pedirAuth('projects/demo-zurdo/accounts:delete', { localId: ultima });
  await esperar(async () => !(await leer('sistema/pioneros')).uids.includes(ultima), 'el uid sigue');
  assert.equal((await leer('sistema/pioneros')).total, 500);
});

test('cálculo diario: da las que faltan y respeta las que hay', async () => {
  const uid = await cuenta('diaria');
  await usuario(uid, { insignias: ['colaborador'] });
  await actividad(uid, { comentarios: 50, posts: [120] });
  calculoDiario();
  assert.deepEqual(await insignias(uid), ['colaborador', 'conversador', 'popular']);
});

test('Colaborador: solo la da y la quita @zurdo', async () => {
  await usuario('zurdo', { official: true });
  await usuario('otraoficial', { official: true });
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const dar = async (yo, uid, d) => {
    const s = Math.floor(Date.now() / 1000);
    const jwt = `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
      iss: 'https://securetoken.google.com/demo-zurdo', aud: 'demo-zurdo', sub: yo, user_id: yo, iat: s, exp: s + 3600, auth_time: s,
    })}.`;
    const r = await fetch('http://127.0.0.1:5001/demo-zurdo/europe-southwest1/darColaborador', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${jwt}` },
      body: JSON.stringify({ data: { uid, dar: d } }),
    });
    const { result, error } = await r.json();
    return error?.status ?? result.ok;
  };
  for (const yo of ['casi', 'otraoficial']) assert.equal(await dar(yo, 'casi', true), 'PERMISSION_DENIED');
  assert.equal(await dar('zurdo', 'casi', true), true);
  assert.deepEqual(await insignias('casi'), ['colaborador', 'pionero']);
  assert.equal(await dar('zurdo', 'casi', false), true);
  assert.deepEqual(await insignias('casi'), ['pionero']);
  assert.equal(await dar('zurdo', 'nadie', true), 'NOT_FOUND');
  assert.equal(await dar('zurdo', 'casi', 'sí'), 'INVALID_ARGUMENT');
});
