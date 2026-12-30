// Cloud Functions de Zurdo: Espacios de audio en directo con LiveKit Cloud.
//
// Las claves de LiveKit son secretos de Firebase (Secret Manager). Se guardan con
//   firebase functions:secrets:set LIVEKIT_URL
//   firebase functions:secrets:set LIVEKIT_API_KEY
//   firebase functions:secrets:set LIVEKIT_API_SECRET
// y nunca están en el código ni en GitHub.
//
// Todo lo que cambia un Espacio (crearlo, dar o quitar la palabra, silenciar,
// expulsar, terminarlo) pasa por aquí: las reglas de Firestore solo dejan a los
// clientes levantar y bajar su propia mano.

import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import * as v1 from 'firebase-functions/v1';
import { setGlobalOptions } from 'firebase-functions/v2';
import { HttpsError, onCall, onRequest } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { onDocumentCreated, onDocumentDeleted, onDocumentUpdated, onDocumentWritten } from 'firebase-functions/v2/firestore';
import { defineSecret } from 'firebase-functions/params';
import { logger } from 'firebase-functions';
import { AccessToken, RoomServiceClient, TrackSource, WebhookReceiver } from 'livekit-server-sdk';
import { esCorto, seguirEnlace, urlPermitida } from './enlaces.js';
import { cuentas, insigniasGanadas, nuevoHasta, plazaDePionero, porTandas, refPioneros } from './insignias.js';

initializeApp();
const db = getFirestore();

const LIVEKIT_URL = defineSecret('LIVEKIT_URL');
const LIVEKIT_API_KEY = defineSecret('LIVEKIT_API_KEY');
const LIVEKIT_API_SECRET = defineSecret('LIVEKIT_API_SECRET');
const secrets = [LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET];

setGlobalOptions({ region: 'europe-southwest1', maxInstances: 10 });

// LiveKit Cloud en el plan gratuito (Build): 100 conexiones a la vez para todo el
// proyecto y 5.000 minutos al mes. Por eso los Espacios son pequeños y se cierran
// solos si el anfitrión desaparece.
const MAX_PONENTES = 5; // además del anfitrión
const MAX_OYENTES = 50;
const MAX_TITULO = 80;
const ANFITRION_AUSENTE_MS = 5 * 60 * 1000;

const SALA = {
  maxParticipants: 1 + MAX_PONENTES + MAX_OYENTES,
  emptyTimeout: 120,
  // Si se van todos, la sala aguanta un poco más que el margen del anfitrión.
  departureTimeout: 330,
};

const LLENO = 'Este Espacio está lleno. Inténtalo más tarde.';
const NO_DISPONIBLE = 'Los Espacios no están disponibles ahora mismo. Vuelve pronto.';

/**
 * Si LiveKit falla al crear o abrir la sala (cuota mensual agotada, límite del
 * plan, servicio caído…), se avisa con un mensaje amable y el resto de Zurdo sigue igual.
 */
function errorDeLivekit(e) {
  // "fetch failed" esconde el motivo (DNS, conexión…) en e.cause.
  const causa = e?.cause ? ` (causa: ${e.cause.code ?? ''} ${e.cause.message ?? e.cause})` : '';
  logger.warn(`LiveKit no disponible: ${e?.message ?? e ?? ''}${causa}`);
  return new HttpsError('unavailable', NO_DISPONIBLE);
}

const espacios = db.collection('espacios');

// Los secretos se leen con trim() por si al guardarlos se coló un espacio o un salto de línea.
const apiKey = () => LIVEKIT_API_KEY.value().trim();
const apiSecret = () => LIVEKIT_API_SECRET.value().trim();

/**
 * LIVEKIT_URL validada y normalizada a wss://: una sola URL (wss:// o https://) sin ruta. Si el secreto está mal
 * guardado (por ejemplo, la URL pegada dos veces), se avisa claramente en el log.
 */
function urlLivekit() {
  const bruta = LIVEKIT_URL.value().trim();
  let u;
  try {
    u = new URL(bruta);
  } catch {
    u = null;
  }
  if (!u || !/^(wss?|https?):$/.test(u.protocol) || (u.pathname !== '/' && u.pathname !== '') || /(wss?|https?):\/\//.test(bruta.slice(6))) {
    logger.error(`LIVEKIT_URL mal guardada: debe ser una sola URL como wss://tu-proyecto.livekit.cloud (tiene ${bruta.length} caracteres)`);
    throw new HttpsError('unavailable', NO_DISPONIBLE);
  }
  return `${u.protocol.replace(/^http/, 'ws')}//${u.host}`; // siempre wss:// (o ws://)
}

/** Cliente de la API de salas: usa https:// (o http://) aunque LIVEKIT_URL sea wss:// (o ws://). */
function salas() {
  const host = urlLivekit().replace(/^ws/, 'http');
  return new RoomServiceClient(host, apiKey(), apiSecret());
}

function exigirSesion(request) {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Tienes que entrar en tu cuenta');
  return uid;
}


/** Las llamadas a LiveKit sobre alguien que ya no está en la sala fallan: da igual. */
async function sinError(accion) {
  try {
    return await accion();
  } catch (e) {
    logger.debug('LiveKit', e?.message ?? e);
    return null;
  }
}

async function terminar(id, motivo) {
  await espacios.doc(id).update({
    estado: 'terminado',
    terminadoEn: FieldValue.serverTimestamp(),
    manos: [],
    oyentes: 0,
    anfitrionFueraDesde: null,
  });
  await sinError(() => salas().deleteRoom(id));
  logger.info(`Espacio ${id} terminado: ${motivo}`);
}

/** Cuenta los oyentes conectados (todos menos el anfitrión y los ponentes). */
function contarOyentes(participantes, e) {
  const voces = new Set([e.anfitrionId, ...(e.ponentes ?? [])]);
  return participantes.filter((p) => !voces.has(p.identity)).length;
}

// ---------------------------------------------------------------------------
// Crear un Espacio (cualquier usuario con sesión iniciada).
// ---------------------------------------------------------------------------
export const crearEspacio = onCall({ secrets }, async (request) => {
  const uid = exigirSesion(request);
  const titulo = String(request.data?.titulo ?? '').trim();
  if (!titulo || titulo.length > MAX_TITULO) {
    throw new HttpsError('invalid-argument', `El título debe tener entre 1 y ${MAX_TITULO} caracteres`);
  }
  const u = (await db.doc(`users/${uid}`).get()).data();
  // Cualquier usuario con sesión y perfil creado puede abrir un Espacio.
  if (!u) {
    throw new HttpsError('failed-precondition', 'Completa tu perfil antes de crear un Espacio');
  }
  const abiertos = await espacios.where('anfitrionId', '==', uid).where('estado', '==', 'directo').limit(1).get();
  if (!abiertos.empty) {
    throw new HttpsError('failed-precondition', 'Ya tienes un Espacio en directo');
  }

  const ref = espacios.doc();
  try {
    await salas().createRoom({ name: ref.id, ...SALA });
  } catch (e) {
    throw errorDeLivekit(e);
  }
  await ref.set({
    titulo,
    anfitrionId: uid,
    anfitrionNombre: u.name ?? '',
    anfitrionHandle: u.handle ?? '',
    estado: 'directo',
    creadoEn: FieldValue.serverTimestamp(),
    ponentes: [],
    manos: [],
    expulsados: [],
    oyentes: 0,
  });
  return { id: ref.id };
});

// ---------------------------------------------------------------------------
// Token para entrar en la sala de LiveKit (solo usuarios autenticados).
// ---------------------------------------------------------------------------
export const tokenEspacio = onCall({ secrets }, async (request) => {
  const uid = exigirSesion(request);
  const id = String(request.data?.espacioId ?? '');
  if (!id) throw new HttpsError('invalid-argument', 'Falta el Espacio');
  const snap = await espacios.doc(id).get();
  const e = snap.data();
  if (!e) throw new HttpsError('not-found', 'Ese Espacio no existe');
  if (e.estado !== 'directo') throw new HttpsError('failed-precondition', 'El Espacio ha terminado');
  if ((e.expulsados ?? []).includes(uid)) {
    throw new HttpsError('permission-denied', 'El anfitrión te ha sacado de este Espacio');
  }

  const anfitrion = e.anfitrionId === uid;
  const ponente = (e.ponentes ?? []).includes(uid);

  // La sala puede haberse cerrado sola (anfitrión desconectado sin avisar).
  let participantes;
  try {
    participantes = await salas().listParticipants(id);
  } catch {
    if (!anfitrion) {
      await terminar(id, 'la sala ya no existe');
      throw new HttpsError('failed-precondition', 'El Espacio ha terminado');
    }
    try {
      await salas().createRoom({ name: id, ...SALA });
    } catch (e) {
      throw errorDeLivekit(e);
    }
    participantes = [];
  }
  const dentro = participantes.some((p) => p.identity === uid);
  if (!anfitrion && !ponente && !dentro && contarOyentes(participantes, e) >= MAX_OYENTES) {
    throw new HttpsError('resource-exhausted', LLENO);
  }

  const u = (await db.doc(`users/${uid}`).get()).data() ?? {};
  const at = new AccessToken(apiKey(), apiSecret(), {
    identity: uid,
    name: u.name ?? '',
    metadata: JSON.stringify({ handle: u.handle ?? '' }),
    ttl: '4h',
  });
  at.addGrant({
    roomJoin: true,
    room: id,
    canSubscribe: true,
    // Solo audio y solo quien tiene la palabra. Nada de datos ni grabación.
    canPublish: anfitrion || ponente,
    canPublishSources: [TrackSource.MICROPHONE],
    canPublishData: false,
    canUpdateOwnMetadata: false,
  });
  return { url: urlLivekit(), token: await at.toJwt() };
});

// ---------------------------------------------------------------------------
// Moderación: el anfitrión da y quita la palabra, silencia, expulsa y termina.
// Un ponente puede dejar la palabra él mismo.
// ---------------------------------------------------------------------------
const PERMISO_PONENTE = { canSubscribe: true, canPublish: true, canPublishData: false, canPublishSources: [TrackSource.MICROPHONE] };
const PERMISO_OYENTE = { canSubscribe: true, canPublish: false, canPublishData: false };

export const moderarEspacio = onCall({ secrets }, async (request) => {
  const uid = exigirSesion(request);
  const id = String(request.data?.espacioId ?? '');
  const accion = String(request.data?.accion ?? '');
  const otro = String(request.data?.uid ?? '');
  const ref = espacios.doc(id);

  const e = (await ref.get()).data();
  if (!e) throw new HttpsError('not-found', 'Ese Espacio no existe');
  if (e.estado !== 'directo') throw new HttpsError('failed-precondition', 'El Espacio ha terminado');
  const anfitrion = e.anfitrionId === uid;

  if (accion === 'dejarPalabra') {
    await ref.update({ ponentes: FieldValue.arrayRemove(uid) });
    await sinError(() => salas().updateParticipant(id, uid, { permission: PERMISO_OYENTE }));
    return { ok: true };
  }

  if (!anfitrion) throw new HttpsError('permission-denied', 'Solo el anfitrión puede hacer eso');

  if (accion === 'terminar') {
    await terminar(id, 'lo cerró el anfitrión');
    return { ok: true };
  }

  if (!otro || otro === uid) throw new HttpsError('invalid-argument', 'Falta la persona');

  switch (accion) {
    case 'darPalabra': {
      await db.runTransaction(async (tx) => {
        const actual = (await tx.get(ref)).data();
        const ponentes = actual.ponentes ?? [];
        if (ponentes.includes(otro)) return;
        if (ponentes.length >= MAX_PONENTES) {
          throw new HttpsError('resource-exhausted', `Ya hay ${MAX_PONENTES} ponentes`);
        }
        if ((actual.expulsados ?? []).includes(otro)) {
          throw new HttpsError('failed-precondition', 'Esa persona fue expulsada');
        }
        tx.update(ref, { ponentes: FieldValue.arrayUnion(otro), manos: FieldValue.arrayRemove(otro) });
      });
      await sinError(() => salas().updateParticipant(id, otro, { permission: PERMISO_PONENTE }));
      break;
    }
    case 'quitarPalabra':
      await ref.update({ ponentes: FieldValue.arrayRemove(otro) });
      await sinError(() => salas().updateParticipant(id, otro, { permission: PERMISO_OYENTE }));
      break;
    case 'bajarMano':
      await ref.update({ manos: FieldValue.arrayRemove(otro) });
      break;
    case 'silenciar': {
      const p = await sinError(() => salas().getParticipant(id, otro));
      for (const t of p?.tracks ?? []) {
        if (t.source === TrackSource.MICROPHONE && !t.muted) {
          await sinError(() => salas().mutePublishedTrack(id, otro, t.sid, true));
        }
      }
      break;
    }
    case 'expulsar':
      await ref.update({
        expulsados: FieldValue.arrayUnion(otro),
        ponentes: FieldValue.arrayRemove(otro),
        manos: FieldValue.arrayRemove(otro),
      });
      await sinError(() => salas().removeParticipant(id, otro));
      break;
    default:
      throw new HttpsError('invalid-argument', 'Acción desconocida');
  }
  return { ok: true };
});

// ---------------------------------------------------------------------------
// Webhook de LiveKit: cuenta los oyentes y termina el Espacio si el anfitrión
// se va (o la sala se cierra). Se configura en LiveKit Cloud → Settings → Webhooks.
// ---------------------------------------------------------------------------
export const webhookLivekit = onRequest({ secrets }, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).end();
    return;
  }
  let evento;
  try {
    const receptor = new WebhookReceiver(apiKey(), apiSecret());
    evento = await receptor.receive(req.rawBody.toString('utf8'), req.get('Authorization'));
  } catch (e) {
    logger.warn('Webhook de LiveKit no válido', e?.message ?? e);
    res.status(401).end();
    return;
  }

  const id = evento.room?.name;
  if (!id) {
    res.status(200).end();
    return;
  }
  const ref = espacios.doc(id);
  const e = (await ref.get()).data();
  if (!e || e.estado !== 'directo') {
    res.status(200).end();
    return;
  }

  try {
    if (evento.event === 'room_finished') {
      await terminar(id, 'la sala se cerró');
    } else if (evento.participant?.identity === e.anfitrionId) {
      // El anfitrión se va o vuelve: se apunta desde cuándo falta. Si no vuelve
      // en 5 minutos, revisarEspacios cierra el Espacio.
      await ref.update({
        anfitrionFueraDesde: evento.event === 'participant_left' ? FieldValue.serverTimestamp() : null,
      });
    } else if (evento.event === 'participant_joined' || evento.event === 'participant_left') {
      const participantes = (await sinError(() => salas().listParticipants(id))) ?? [];
      const update = { oyentes: contarOyentes(participantes, e) };
      // Quien se va deja de pedir la palabra.
      if (evento.event === 'participant_left' && evento.participant?.identity) {
        update.manos = FieldValue.arrayRemove(evento.participant.identity);
      }
      await ref.update(update);
    }
  } catch (err) {
    logger.error('Webhook de LiveKit', err);
  }
  res.status(200).end();
});

// ---------------------------------------------------------------------------
// Cada minuto: cierra los Espacios cuyo anfitrión lleva 5 minutos desconectado
// y actualiza los oyentes. Funciona aunque no esté configurado el webhook.
// ---------------------------------------------------------------------------
// Cloud Scheduler no está disponible en europe-southwest1: esta función (y solo
// esta) va en europe-west1. Las demás siguen en europe-southwest1.
export const revisarEspacios = onSchedule(
  { schedule: 'every 1 minutes', region: 'europe-west1', secrets },
  async () => {
  const vivos = await espacios.where('estado', '==', 'directo').get();
  const ahora = Date.now();
  for (const doc of vivos.docs) {
    const e = doc.data();
    try {
      let participantes;
      try {
        participantes = await salas().listParticipants(doc.id);
      } catch {
        participantes = null; // La sala ya no existe en LiveKit.
      }
      const anfitrionDentro = participantes?.some((p) => p.identity === e.anfitrionId) ?? false;
      if (anfitrionDentro) {
        const update = { oyentes: contarOyentes(participantes, e) };
        if (e.anfitrionFueraDesde) update.anfitrionFueraDesde = null;
        await doc.ref.update(update);
        continue;
      }
      // Ni siquiera entró: se cuenta desde que se creó.
      const desde = (e.anfitrionFueraDesde ?? e.creadoEn)?.toMillis?.() ?? ahora;
      if (ahora - desde >= ANFITRION_AUSENTE_MS) {
        await terminar(doc.id, 'el anfitrión lleva 5 minutos desconectado');
      } else if (!e.anfitrionFueraDesde) {
        await doc.ref.update({ anfitrionFueraDesde: FieldValue.serverTimestamp() });
      }
    } catch (err) {
      logger.error(`revisarEspacios ${doc.id}`, err);
    }
  }
  },
);

// ===========================================================================
// Ediciones: copias del texto en otros documentos
// ===========================================================================
//
// Al editar una publicación o un comentario, su texto está copiado en:
//  - las citas y los «compartidos» de otras personas (quote.text en posts/),
//  - los avisos que generaron (users/{uid}/notifications/{id}).text.
// La primera foto de una publicación también está copiada en las citas (quote.imageUrl).
// Las denuncias (reports/) NO se tocan: moderación necesita el texto denunciado.
//
// Los disparadores de Firestore tienen que estar en la región de la base de datos.
// Solo actúan si ha cambiado `text` o `imageUrls`; con un «me gusta» o un contador salen
// sin hacer nada. No pueden entrar en bucle: escriben quote.* (no text) en otras
// publicaciones, así que el disparador que provocan sale en la primera comprobación.

const REGION_FIRESTORE = 'europe-west1';
const MAX_TEXTO_CITA = 500; // Igual que en ZurdoService.repost (_recortar).
const MAX_TEXTO_AVISO = 120; // Igual que en ZurdoService._notify.

/** Mismo recorte que _recortar() en la app. */
function recortarCita(t) {
  return t.length <= MAX_TEXTO_CITA ? t : `${t.substring(0, MAX_TEXTO_CITA - 1)}…`;
}

/** Mismo recorte que _notify() en la app. */
function recortarAviso(t) {
  return t.length > MAX_TEXTO_AVISO ? `${t.substring(0, MAX_TEXTO_AVISO - 3)}...` : t;
}

/** Lo que muestra la cita de una publicación (igual que en ZurdoService.repost). */
function textoDeCita(post) {
  const t = post.text ?? '';
  if (t) return recortarCita(t);
  return recortarCita(post.link ?? (post.videoUrl ? '🎥 Vídeo' : ''));
}

/** Actualiza sin romper el resto si un documento ya no existe (p. ej. un aviso borrado). */
function actualizar(escritor, ref, datos) {
  escritor.update(ref, datos).catch((e) => logger.warn(`No se pudo actualizar ${ref.path}`, e?.message ?? e));
}

/** Avisos con ese postId (en todos los usuarios) que cumplen [filtro]. */
async function avisosDe(postId, filtro) {
  const s = await db.collectionGroup('notifications').where('postId', '==', postId).get();
  return s.docs.filter((d) => filtro(d.data()));
}

/**
 * Pone [texto] en quote.text de las publicaciones que citan algo, y en los avisos
 * de «compartido» de las que no añadieron texto propio (esos avisos enseñan lo citado).
 */
async function actualizarCitas(citas, texto, escritor) {
  for (const c of citas) {
    actualizar(escritor, c.ref, { 'quote.text': texto });
    if (!(c.data().text ?? '')) {
      const avisos = await avisosDe(c.id, (n) => n.type === 'repost' && n.fromId === c.data().authorId);
      for (const a of avisos) actualizar(escritor, a.ref, { text: recortarAviso(texto) });
    }
  }
}

/**
 * Archivo de Storage de una foto, solo si está en la carpeta de esa publicación y en
 * nuestro bucket (null si no): nunca se borra nada de otra persona ni de otro post.
 */
function archivoDeFoto(url, autorId, postId) {
  const m = /^https:\/\/firebasestorage\.googleapis\.com\/v0\/b\/([^/]+)\/o\/([^?]+)/.exec(url);
  if (!m) return null;
  let ruta;
  try {
    ruta = decodeURIComponent(m[2]);
  } catch {
    return null;
  }
  const carpeta = `posts/${autorId}/${postId}/`;
  const nombre = ruta.slice(carpeta.length);
  if (!ruta.startsWith(carpeta) || !nombre || nombre.includes('/')) return null;
  const bucket = getStorage().bucket();
  return m[1] === bucket.name ? bucket.file(ruta) : null;
}

/**
 * Han cambiado las fotos: las citas pasan a enseñar la primera actual y se borran de
 * Storage las que se quitaron, salvo que otra publicación (o esta) aún las use.
 */
async function alCambiarFotos(postId, antes, citas) {
  // Se lee la versión actual: con dos ediciones seguidas, los avisos pueden llegar en
  // otro orden y la foto de `despues` podría estar ya borrada.
  const actual = (await db.doc(`posts/${postId}`).get()).data();
  const primera = actual?.imageUrls?.[0] ?? null;
  if (actual) {
    const escritor = db.bulkWriter();
    for (const c of citas) {
      if ((c.data().quote.imageUrl ?? null) === primera) continue;
      actualizar(escritor, c.ref, { 'quote.imageUrl': primera ?? FieldValue.delete() });
    }
    await escritor.close();
  }

  const siguen = new Set(actual?.imageUrls ?? []);
  for (const url of new Set((antes.imageUrls ?? []).filter((u) => !siguen.has(u)))) {
    const archivo = archivoDeFoto(url, antes.authorId, postId);
    if (!archivo) continue;
    const posts = db.collection('posts');
    const [enPosts, enCitas] = await Promise.all([
      posts.where('imageUrls', 'array-contains', url).limit(1).get(),
      posts.where('quote.imageUrl', '==', url).limit(1).get(),
    ]);
    if (!enPosts.empty || !enCitas.empty) {
      logger.info(`${archivo.name} no se borra: otra publicación la usa`);
      continue;
    }
    try {
      await archivo.delete({ ignoreNotFound: true });
    } catch (e) {
      logger.error(`No se pudo borrar ${archivo.name}`, e?.message ?? e);
    }
  }
}

export const copiasAlEditarPost = onDocumentUpdated(
  { document: 'posts/{postId}', region: REGION_FIRESTORE },
  async (event) => {
    const antes = event.data?.before.data();
    const despues = event.data?.after.data();
    if (!antes || !despues) return;
    const cambiaTexto = antes.text !== despues.text;
    const cambianFotos = JSON.stringify(antes.imageUrls ?? []) !== JSON.stringify(despues.imageUrls ?? []);
    if (!cambiaTexto && !cambianFotos) return;
    const { postId } = event.params;
    const escritor = db.bulkWriter();

    // 1) Citas y compartidos de esta publicación (no los de sus comentarios).
    const citas = (await db.collection('posts').where('quote.postId', '==', postId).get())
      .docs.filter((d) => !d.data().quote?.commentId);
    if (cambiaTexto) await actualizarCitas(citas, textoDeCita(despues), escritor);

    // 2) Si esta publicación cita a otra, el aviso que recibió el autor original.
    if (cambiaTexto && despues.quote) {
      const texto = despues.text ? despues.text : (despues.quote.text ?? '');
      const avisos = await avisosDe(postId, (n) => n.type === 'repost' && n.fromId === despues.authorId);
      for (const a of avisos) actualizar(escritor, a.ref, { text: recortarAviso(texto) });
    }

    await escritor.close();

    // 3) Fotos: citas al día y, después, fuera de Storage las que ya nadie usa.
    if (cambianFotos) await alCambiarFotos(postId, antes, citas);
    logger.info(`Post ${postId} editado: ${citas.length} citas actualizadas`);
  },
);

export const copiasAlEditarComentario = onDocumentUpdated(
  { document: 'posts/{postId}/comments/{commentId}', region: REGION_FIRESTORE },
  async (event) => {
    const antes = event.data?.before.data();
    const despues = event.data?.after.data();
    if (!antes || !despues || antes.text === despues.text) return;
    const { postId, commentId } = event.params;
    const escritor = db.bulkWriter();

    // 1) Citas y compartidos de este comentario.
    const citas = (await db.collection('posts').where('quote.postId', '==', postId).get())
      .docs.filter((d) => d.data().quote?.commentId === commentId);
    await actualizarCitas(citas, despues.text ?? '', escritor);

    // 2) Avisos de «comentario» o «respuesta» que generó. No guardan el id del
    //    comentario, así que se reconocen por publicación, autor y texto anterior.
    const anterior = recortarAviso(antes.text ?? '');
    const avisos = await avisosDe(postId, (n) =>
      (n.type === 'comment' || n.type === 'reply') && n.fromId === despues.authorId && n.text === anterior);
    for (const a of avisos) actualizar(escritor, a.ref, { text: recortarAviso(despues.text ?? '') });

    await escritor.close();
    logger.info(`Comentario ${postId}/${commentId} editado: ${citas.length} citas actualizadas`);
  },
);

// ===========================================================================
// Encuestas
// ===========================================================================
//
// La encuesta (opciones y días) va en la publicación y no cambia. Aquí se guarda cada
// voto en posts/{id}/votos/{uid}, que solo puede leer su dueño, y el recuento en
// posts/{id}/encuesta/resultado. El recuento no está en la publicación para que cada
// voto no la vuelva a mandar a todos los que la tienen en pantalla.

const DIA_MS = 24 * 60 * 60 * 1000;
// Misma fecha que en firestore.rules (verificado) y en la app (kVerificacionDesde).
const VERIFICACION_DESDE = Date.UTC(2026, 11, 12, 15);

/** Igual que verificado() en firestore.rules: sin correo verificado no se vota. */
async function exigirVerificado(request) {
  const t = request.auth.token;
  if (t.email_verified === true || t.firebase?.sign_in_provider !== 'password') return;
  const creada = (await db.doc(`users/${request.auth.uid}`).get()).data()?.createdAt?.toMillis?.();
  if (!(creada < VERIFICACION_DESDE)) {
    throw new HttpsError('permission-denied', 'Verifica tu correo para poder votar');
  }
}

export const votarEncuesta = onCall(async (request) => {
  const uid = exigirSesion(request);
  const postId = request.data?.postId;
  const opcion = request.data?.opcion;
  if (typeof postId !== 'string' || !postId || postId.includes('/')) {
    throw new HttpsError('invalid-argument', 'Falta la encuesta');
  }
  await exigirVerificado(request);

  const post = db.doc(`posts/${postId}`);
  const voto = post.collection('votos').doc(uid);
  const resultado = post.collection('encuesta').doc('resultado');
  // En la transacción, dos votos a la vez (o el mismo dos veces) no se pisan.
  return db.runTransaction(async (tx) => {
    const [p, v, r] = await tx.getAll(post, voto, resultado);
    const encuesta = p.data()?.encuesta;
    if (!encuesta) throw new HttpsError('not-found', 'Esa encuesta ya no existe');
    const n = encuesta.opciones.length;
    if (!Number.isInteger(opcion) || opcion < 0 || opcion >= n) {
      throw new HttpsError('invalid-argument', 'Esa opción no existe');
    }
    if (v.exists) throw new HttpsError('already-exists', 'Ya has votado en esta encuesta');
    if (Date.now() >= p.data().createdAt.toMillis() + encuesta.dias * DIA_MS) {
      throw new HttpsError('deadline-exceeded', 'La encuesta ha terminado');
    }
    const votos = Array.from({ length: n }, (_, i) => r.data()?.votos?.[i] ?? 0);
    votos[opcion] += 1;
    // Sin fecha: el voto no guarda nada más que lo necesario. `uid` sirve para borrarlo
    // si la persona elimina su cuenta.
    tx.create(voto, { uid, opcion });
    tx.set(resultado, { votos });
    return { votos };
  });
});

/** Al borrar una publicación con encuesta (desde la app o al borrar la cuenta), sus votos. */
export const borrarEncuesta = onDocumentDeleted(
  { document: 'posts/{postId}', region: REGION_FIRESTORE },
  async (event) => {
    if (!event.data?.data()?.encuesta) return;
    const post = event.data.ref;
    await Promise.all([
      db.recursiveDelete(post.collection('votos')),
      db.recursiveDelete(post.collection('encuesta')),
    ]);
  },
);

/**
 * Al eliminar una cuenta se borra qué votó (y su plaza de Pionero); el recuento se queda igual. Se espera a que
 * desaparezca de Firebase Auth, y no solo su perfil: si no, borrando y volviendo a crear
 * el perfil se podría votar dos veces.
 */
export const borrarVotosDeCuenta = v1.region(REGION_FIRESTORE).auth.user().onDelete(async (user) => {
  const votos = await db.collectionGroup('votos').where('uid', '==', user.uid).get();
  const escritor = db.bulkWriter();
  for (const v of votos.docs) escritor.delete(v.ref);
  await escritor.close();
  // Tampoco queda su uid entre los pioneros. Su plaza no se vuelve a dar.
  const pioneros = await refPioneros(db).get();
  if (pioneros.data()?.uids.includes(user.uid)) {
    await pioneros.ref.update({ uids: FieldValue.arrayRemove(user.uid) });
  }
});

// ===========================================================================
// Insignias (ver insignias.js)
// ===========================================================================

/** Al registrarse: «Nuevo» durante 14 días y «Pionero» si quedan plazas. */
export const insigniasAlRegistrarse = onDocumentCreated(
  { document: 'users/{uid}', region: REGION_FIRESTORE },
  async (event) => {
    const { uid } = event.params;
    // La fecha de la cuenta, no la del perfil: borrarlo y crearlo otra vez no la cambia.
    const cuenta = await getAuth().getUser(uid).catch(() => null);
    const hasta = nuevoHasta(Date.parse(cuenta?.metadata.creationTime ?? event.time));
    const pionero = await plazaDePionero(db, uid);
    if (!hasta && !pionero) return;
    await event.data.ref.update({
      ...(hasta && { nuevoHasta: hasta }),
      ...(pionero && { insignias: FieldValue.arrayUnion('pionero') }),
    });
  },
);

/**
 * Una vez al día: «Conversador» y «Popular». Solo mira a quien ha usado la app en las
 * últimas 48 horas (lo sabe Firebase Auth, sin leer Firestore) y aún no tiene las dos.
 * Quien las gane mientras no entra las recibe cuando vuelva.
 */
export const insigniasDiarias = onSchedule(
  { schedule: '0 5 * * *', timeZone: 'Europe/Madrid', region: 'europe-west1', timeoutSeconds: 540, maxInstances: 1 },
  async () => {
    const desde = Date.now() - 48 * 60 * 60 * 1000;
    const activas = (await cuentas(getAuth())).filter(({ metadata: m }) =>
      Date.parse(m.lastRefreshTime ?? m.lastSignInTime ?? m.creationTime) >= desde);
    let dadas = 0;
    await porTandas(activas, 10, async ({ uid }) => {
      try {
        const perfil = await db.doc(`users/${uid}`).get();
        if (!perfil.exists || perfil.data().official === true) return;
        const nuevas = await insigniasGanadas(db, uid, perfil.data().insignias);
        if (!nuevas.length) return;
        await perfil.ref.update({ insignias: FieldValue.arrayUnion(...nuevas) });
        dadas += nuevas.length;
      } catch (e) {
        logger.error(`Insignias de ${uid}`, e?.message ?? e);
      }
    });
    logger.info(`Insignias: ${activas.length} personas activas, ${dadas} insignias nuevas`);
  },
);

/** «Colaborador» la da y la quita a mano la cuenta oficial @zurdo, y solo ella. */
export const darColaborador = onCall(async (request) => {
  const yo = (await db.doc(`users/${exigirSesion(request)}`).get()).data();
  if (yo?.official !== true || yo.handle !== 'zurdo') {
    throw new HttpsError('permission-denied', 'Solo @zurdo puede dar esta insignia');
  }
  const { uid, dar } = request.data ?? {};
  if (typeof uid !== 'string' || !uid || uid.includes('/') || typeof dar !== 'boolean') {
    throw new HttpsError('invalid-argument', 'Falta la persona');
  }
  try {
    await db.doc(`users/${uid}`).update({
      insignias: dar ? FieldValue.arrayUnion('colaborador') : FieldValue.arrayRemove('colaborador'),
    });
  } catch (e) {
    if (e?.code === 5) throw new HttpsError('not-found', 'Ese usuario ya no existe');
    throw e;
  }
  return { ok: true };
});

// ── Vista previa de los chats ──────────────────────────────────────────────
// La lista de chats muestra el último mensaje (lastText, lastFrom, lastMessageId).
// Desde la 1.11.0 las reglas exigen que coincida con el mensaje que se crea o se
// elimina en la misma operación. Las versiones anteriores no envían lastMessageId y
// las reglas las aceptan sin comprobarlo (fase 1): estas funciones dejan la vista
// previa como debe estar. Solo escriben si algo no coincide, así que no hay bucle:
// tras su propia escritura, la siguiente ejecución ya lo encuentra todo bien.

const SOLO_FOTO = '📷 Foto';
const MENSAJE_ELIMINADO = 'Mensaje eliminado';

// Igual que ZurdoService.resumenDeMensaje en la app (unidades UTF-16, como Dart).
function resumenDeMensaje(linea) {
  if (linea.length <= 100) return linea;
  let corte = 97;
  const u = linea.charCodeAt(corte - 1);
  if (u >= 0xd800 && u <= 0xdbff) corte--;
  return `${linea.substring(0, corte)}...`;
}

function previaDeMensaje(m) {
  if (m.eliminado === true) return MENSAJE_ELIMINADO;
  const texto = m.text ?? '';
  return resumenDeMensaje(m.imageUrl && texto !== SOLO_FOTO ? `📷 ${texto}` : texto);
}

async function repararVistaPrevia(chatId) {
  const chatRef = db.doc(`chats/${chatId}`);
  await db.runTransaction(async (tx) => {
    const chat = await tx.get(chatRef);
    if (!chat.exists) return;
    const ultimos = await tx.get(chatRef.collection('messages').orderBy('createdAt', 'desc').limit(1));
    const c = chat.data();
    if (ultimos.empty) {
      if ((c.lastText ?? '') !== '') tx.update(chatRef, { lastText: '' });
      return;
    }
    const m = ultimos.docs[0];
    const esperado = { lastText: previaDeMensaje(m.data()), lastFrom: m.data().from, lastMessageId: m.id };
    if (Object.entries(esperado).every(([k, v]) => c[k] === v)) return;
    tx.update(chatRef, esperado);
    logger.info(`Vista previa del chat ${chatId} corregida`);
  });
}

// Cada mensaje que se crea, se elimina para todos o se borra.
export const vistaPreviaAlCambiarMensaje = onDocumentWritten(
  { document: 'chats/{chatId}/messages/{messageId}', region: REGION_FIRESTORE },
  (event) => repararVistaPrevia(event.params.chatId),
);

// Cambios de la vista previa hechos a mano (no al marcar como leído).
export const vistaPreviaAlCambiarChat = onDocumentWritten(
  { document: 'chats/{chatId}', region: REGION_FIRESTORE },
  async (event) => {
    const antes = event.data?.before.data();
    const despues = event.data?.after.data();
    if (!despues) return;
    if (antes && ['lastText', 'lastFrom', 'lastMessageId'].every((k) => antes[k] === despues[k])) return;
    await repararVistaPrevia(event.params.chatId);
  },
);

// --- Enlaces cortos de Instagram y Facebook ---

// Los ya resueltos, mientras viva la instancia: un mismo enlace lo ve mucha gente.
const enlacesResueltos = new Map();

/** La dirección real de un enlace de «compartir», para poder incrustar la publicación. */
export const enlaceReal = onCall(async (request) => {
  exigirSesion(request);
  const texto = request.data?.url;
  const u = typeof texto === 'string' && texto.length <= 500 ? urlPermitida(texto) : null;
  if (!u || !esCorto(u)) throw new HttpsError('invalid-argument', 'Ese enlace no se puede consultar');
  if (enlacesResueltos.has(u.href)) return { url: enlacesResueltos.get(u.href) };
  let url;
  try {
    url = await seguirEnlace(u.href);
  } catch (e) {
    logger.warn(`enlaceReal: ${e?.message ?? e}`);
    throw new HttpsError('unavailable', 'No se pudo consultar el enlace');
  }
  if (!url) {
    logger.info(`enlaceReal: sin resultado para ${u.hostname}${u.pathname}`);
    return { url: null };
  }
  if (enlacesResueltos.size >= 1000) enlacesResueltos.clear();
  enlacesResueltos.set(u.href, url);
  return { url };
});
