// Zurdo como destino del menú «Compartir» (Web Share Target, ver manifest.json).
//
// El sistema envía un POST multipart a /compartir con title, text, url y fotos.
// Un servidor estático no puede leerlo, así que lo recoge este service worker:
// guarda las fotos en la caché «zurdo-compartido» y redirige a
// /?compartir=1&title=…&text=…&url=…, donde la app (lib/services/compartir_web.dart)
// lo recoge y abre el editor de nueva publicación.
//
// Su ámbito es solo /compartir, para no chocar con flutter_service_worker.js.

const CACHE = 'zurdo-compartido';
const MAX_FOTOS = 4;
const BASE = new URL('./', self.location);
const DESTINO = new URL('compartir', BASE);

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'POST' || url.origin !== DESTINO.origin || url.pathname !== DESTINO.pathname) {
    return;
  }
  event.respondWith(recibir(event.request));
});

async function recibir(request) {
  const app = new URL(BASE);
  app.searchParams.set('compartir', '1');
  try {
    const datos = await request.formData();
    await caches.delete(CACHE);
    const fotos = datos
      .getAll('fotos')
      .filter((f) => f instanceof File && f.type.startsWith('image/'))
      .slice(0, MAX_FOTOS);
    if (fotos.length) {
      const cache = await caches.open(CACHE);
      await Promise.all(
        fotos.map((f, i) =>
          cache.put(new URL(`compartido/${i}`, BASE), new Response(f, { headers: { 'content-type': f.type } })),
        ),
      );
    }
    for (const clave of ['title', 'text', 'url']) {
      const valor = datos.get(clave);
      if (typeof valor === 'string' && valor.trim()) app.searchParams.set(clave, valor);
    }
  } catch (_) {
    // Si algo falla, al menos se abre Zurdo con el editor vacío.
  }
  return Response.redirect(app.href, 303);
}
