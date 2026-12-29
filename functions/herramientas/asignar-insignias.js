// Asigna las insignias a quienes ya estaban registrados. Se puede repetir sin problema:
// solo añade lo que falta.
//
//   node herramientas/asignar-insignias.js --proyecto zurdo-baredogames              (prueba: no escribe nada)
//   node herramientas/asignar-insignias.js --proyecto zurdo-baredogames --escribir   (de verdad)
//
// Usa tu sesión de Google Cloud, sin claves descargadas:
//   gcloud auth application-default login
// Ver INSIGNIAS.md.

import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { MAX_PIONEROS, cuentas, insigniasGanadas, nuevoHasta, porTandas, refPioneros } from '../insignias.js';

const args = process.argv.slice(2);
const proyecto = args[args.indexOf('--proyecto') + 1];
const escribir = args.includes('--escribir');
const raros = args.filter((a) => a.startsWith('--') && !['--proyecto', '--escribir'].includes(a));
if (!args.includes('--proyecto') || !proyecto || proyecto.startsWith('--') || raros.length) {
  console.error('Uso: node herramientas/asignar-insignias.js --proyecto ID [--escribir]');
  process.exit(1);
}

const emulador = Boolean(process.env.FIRESTORE_EMULATOR_HOST);
// Con la sesión de una persona, Google exige decir a qué proyecto se carga el uso de las API.
process.env.GOOGLE_CLOUD_QUOTA_PROJECT = proyecto;
if (!emulador) {
  try {
    await applicationDefault().getAccessToken();
  } catch (e) {
    console.error(`No hay una sesión de Google Cloud válida: ${e.message}\n`);
    console.error('Inicia sesión y repite:  gcloud auth application-default login');
    process.exit(1);
  }
}
initializeApp({ projectId: proyecto, ...(emulador ? {} : { credential: applicationDefault() }) });
const db = getFirestore();

console.log(`Proyecto: ${proyecto}${emulador ? ' (emulador)' : ''}`);
console.log(escribir ? 'MODO REAL: se van a escribir cambios.\n' : 'MODO DE PRUEBA: no se escribe nada.\n');

const creadas = new Map((await cuentas(getAuth())).map((c) => [c.uid, Date.parse(c.metadata.creationTime)]));
const perfiles = (await db.collection('users').select('handle', 'official', 'insignias', 'nuevoHasta', 'createdAt').get())
  .docs.map((d) => ({ uid: d.id, ref: d.ref, ...d.data() }))
  // La fecha buena es la de Auth: createdAt lo escribe la app.
  .map((u) => ({ ...u, creada: creadas.get(u.uid) ?? u.createdAt?.toMillis?.() ?? Date.now() }))
  .filter((u) => u.official !== true)
  .sort((a, b) => a.creada - b.creada || (a.uid < b.uid ? -1 : 1));

/** Reparte las plazas libres por orden de llegada, sin quitárselas a quien ya la tiene. */
function repartir(registro) {
  const uids = [...(registro?.uids ?? [])];
  const libres = Math.max(0, MAX_PIONEROS - (registro?.total ?? 0));
  const nuevas = perfiles.filter((u) => !uids.includes(u.uid)).slice(0, libres).map((u) => u.uid);
  return { listo: true, total: (registro?.total ?? 0) + nuevas.length, uids: [...uids, ...nuevas] };
}

let registro;
if (escribir) {
  // En transacción: puede registrarse alguien mientras tanto.
  registro = await db.runTransaction(async (tx) => {
    const r = repartir((await tx.get(refPioneros(db))).data());
    tx.set(refPioneros(db), r);
    return r;
  });
} else {
  registro = repartir((await refPioneros(db).get()).data());
}

const pioneros = new Set(registro.uids);
const totales = {};
let cambian = 0;
let fallos = 0;
await porTandas(perfiles, 10, async (u) => {
  try {
    const tiene = u.insignias ?? [];
    const dar = await insigniasGanadas(db, u.uid, tiene);
    if (pioneros.has(u.uid) && !tiene.includes('pionero')) dar.unshift('pionero');
    const nuevo = u.nuevoHasta ? null : nuevoHasta(u.creada);
    if (!dar.length && !nuevo) return;
    if (escribir) {
      await u.ref.update({
        ...(dar.length && { insignias: FieldValue.arrayUnion(...dar) }),
        ...(nuevo && { nuevoHasta: nuevo }),
      });
    }
    cambian++;
    const nombres = [...dar, ...(nuevo ? ['nuevo'] : [])];
    for (const n of nombres) totales[n] = (totales[n] ?? 0) + 1;
    console.log(`@${u.handle ?? u.uid}: ${nombres.join(', ')}`);
  } catch (e) {
    fallos++;
    console.error(`@${u.handle ?? u.uid}: ERROR ${e.message}`);
  }
});

console.log(`\n${perfiles.length} perfiles revisados, ${cambian} con insignias nuevas:`, totales);
console.log(`Plazas de Pionero: ${registro.total} de ${MAX_PIONEROS}`);
if (fallos) console.error(`${fallos} perfiles han fallado. Puedes repetir el script.`);
console.log(escribir ? 'Cambios guardados.' : 'No se ha escrito nada. Para hacerlo de verdad, añade --escribir');
process.exit(fallos ? 1 : 0);
