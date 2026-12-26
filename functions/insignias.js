// Insignias: quién gana cuál. Lo usan las Cloud Functions (index.js) y el script para
// los usuarios que ya existían (herramientas/asignar-insignias.js).
//
// En users/{uid}:
//   insignias:   lista con 'pionero', 'conversador', 'popular' y 'colaborador'
//   nuevoHasta:  hasta cuándo se ve «Nuevo» (así nadie tiene que quitarla después)
// Las reglas no dejan que la app escriba ninguno de los dos.
//
// En sistema/pioneros (nadie lo lee desde la app):
//   { listo, total, uids }  plazas de Pionero dadas. Hasta que el script lo crea, los
//   registros nuevos no reciben plaza: las reparte él, por orden de llegada.

import { AggregateField, FieldValue, Timestamp } from 'firebase-admin/firestore';

export const MAX_PIONEROS = 500;
export const DIAS_NUEVO = 14;
export const RESPUESTAS_CONVERSADOR = 50;
export const ME_GUSTA_POPULAR = 100;
const DIA_MS = 24 * 60 * 60 * 1000;
/** Publicaciones y comentarios que se miran como mucho para descontar los propios. */
const MAX_REVISAR = 300;

export const refPioneros = (db) => db.doc('sistema/pioneros');

/** Hasta cuándo es nueva una cuenta creada en [creadaMs]; null si ya no lo es. */
export function nuevoHasta(creadaMs, ahora = Date.now()) {
  const hasta = creadaMs + DIAS_NUEVO * DIA_MS;
  return hasta > ahora ? Timestamp.fromMillis(hasta) : null;
}

/** Da una plaza de Pionero si quedan. Repetirlo con la misma persona no gasta otra. */
export function plazaDePionero(db, uid) {
  const ref = refPioneros(db);
  return db.runTransaction(async (tx) => {
    const d = (await tx.get(ref)).data();
    if (!d?.listo) return false;
    if (d.uids.includes(uid)) return true;
    if (d.total >= MAX_PIONEROS) return false;
    tx.update(ref, { total: d.total + 1, uids: FieldValue.arrayUnion(uid) });
    return true;
  });
}

/** Cuántos «me gusta» son del propio autor. */
async function propios(consulta, uid) {
  const docs = (await consulta.limit(MAX_REVISAR).select().get()).docs;
  if (!docs.length) return 0;
  const likes = await docs[0].ref.firestore.getAll(...docs.map((d) => d.ref.collection('likes').doc(uid)));
  return likes.filter((l) => l.exists).length;
}

/** ¿Ha recibido ME_GUSTA_POPULAR «me gusta» de otras personas? */
async function esPopular(db, uid) {
  const consultas = [db.collection('posts'), db.collectionGroup('comments')]
    .map((c) => c.where('authorId', '==', uid).where('likeCount', '>', 0));
  const sumas = await Promise.all(consultas.map(async (q) =>
    (await q.aggregate({ suma: AggregateField.sum('likeCount'), n: AggregateField.count() }).get()).data()));
  const suma = sumas.reduce((a, s) => a + (s.suma ?? 0), 0);
  const n = sumas.reduce((a, s) => a + s.n, 0);
  if (suma < ME_GUSTA_POPULAR) return false;
  // En cada publicación hay como mucho un «me gusta» propio: descontando uno por cada
  // una ya basta casi siempre, sin leer nada más.
  if (suma - n >= ME_GUSTA_POPULAR) return true;
  if (n > MAX_REVISAR) return false;
  const mios = await Promise.all(consultas.map((q) => propios(q, uid)));
  return suma - mios[0] - mios[1] >= ME_GUSTA_POPULAR;
}

/** Insignias por actividad que ha ganado y aún no tiene. Las ganadas no se pierden. */
export async function insigniasGanadas(db, uid, tiene = []) {
  const [conversador, popular] = await Promise.all([
    !tiene.includes('conversador') && db.collectionGroup('comments').where('authorId', '==', uid).count().get()
      .then((s) => s.data().count >= RESPUESTAS_CONVERSADOR),
    !tiene.includes('popular') && esPopular(db, uid),
  ]);
  return [...(conversador ? ['conversador'] : []), ...(popular ? ['popular'] : [])];
}

/** Aplica [f] a todos, de [n] en [n]. */
export async function porTandas(lista, n, f) {
  const r = [];
  for (let i = 0; i < lista.length; i += n) r.push(...await Promise.all(lista.slice(i, i + n).map(f)));
  return r;
}

/** Todas las cuentas de Firebase Auth (no gasta lecturas de Firestore). */
export async function cuentas(auth) {
  const todas = [];
  let pagina;
  do {
    const r = await auth.listUsers(1000, pagina);
    todas.push(...r.users);
    pagina = r.pageToken;
  } while (pagina);
  return todas;
}
