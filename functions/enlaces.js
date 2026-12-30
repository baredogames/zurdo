// Averigua a qué publicación lleva un enlace corto de Instagram o Facebook.

const HOSTS = new Set(['instagram.com', 'www.instagram.com', 'facebook.com', 'www.facebook.com', 'm.facebook.com',
  'web.facebook.com', 'fb.watch']);
const MAX_SALTOS = 6;
const AGENTE = 'Mozilla/5.0 (compatible; Zurdo/1.0; +https://zurdo-baredogames.web.app)';

/** La URL si es https y de Instagram o Facebook; si no, null. Se comprueba en cada salto. */
export function urlPermitida(texto, base) {
  let u;
  try {
    u = new URL(texto, base);
  } catch {
    return null;
  }
  return u.protocol === 'https:' && !u.port && !u.username && !u.password && HOSTS.has(u.hostname) ? u : null;
}

export const esCorto = (u) => u.hostname === 'fb.watch' || /^\/share\/./.test(u.pathname);

/** Si piden iniciar sesión, la dirección a la que se quería ir está en `next`. */
function sinLogin(u) {
  if (!/^\/(accounts\/)?login/.test(u.pathname)) return u;
  const next = u.searchParams.get('next');
  return next ? urlPermitida(next, u) : null;
}

/** Dirección real del enlace corto, o null si no se puede saber. */
export async function seguirEnlace(texto, pedir = fetch) {
  let u = urlPermitida(texto);
  for (let i = 0; u && i < MAX_SALTOS; i++) {
    if (!esCorto(u)) return u.href;
    const r = await pedir(u.href, {
      redirect: 'manual',
      headers: { 'user-agent': AGENTE, 'accept-language': 'es' },
      signal: AbortSignal.timeout(5000),
    });
    const destino = r.headers.get('location');
    if (r.status >= 300 && r.status < 400 && destino) {
      await r.body?.cancel();
      const siguiente = urlPermitida(destino, u);
      u = siguiente && sinLogin(siguiente);
      continue;
    }
    if (r.status !== 200) {
      await r.body?.cancel();
      return null;
    }
    // Sin redirección: la dirección real suele venir en la propia página.
    const html = await r.text();
    const og = html.match(/<meta[^>]+property="og:url"[^>]+content="([^"]+)"/) ?? html.match(/<link[^>]+rel="canonical"[^>]+href="([^"]+)"/);
    const real = og && urlPermitida(og[1].replaceAll('&amp;', '&'), u);
    return real && !esCorto(real) ? real.href : null;
  }
  return null;
}
