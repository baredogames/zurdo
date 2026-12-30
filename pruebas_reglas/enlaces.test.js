// Pruebas de functions/enlaces.js, sin red ni emulador:  npm run test:enlaces
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { seguirEnlace, urlPermitida } from '../functions/enlaces.js';

const salta = (a) => new Response(null, { status: 302, headers: { location: a } });
const web = (mapa) => async (url) => {
  assert.ok(url in mapa, `petición inesperada: ${url}`);
  return mapa[url];
};
const corto = 'https://www.instagram.com/share/abc';

test('sigue la redirección hasta la publicación', async () => {
  const real = 'https://www.instagram.com/reel/XYZ123/?a=1';
  assert.equal(await seguirEnlace(corto, web({ [corto]: salta('/share/r/abc'), 'https://www.instagram.com/share/r/abc': salta(real) })), real);
});

test('saca la dirección de la página de inicio de sesión', async () => {
  const fb = 'https://www.facebook.com/share/p/abc/';
  const real = 'https://www.facebook.com/x/posts/1/';
  assert.equal(await seguirEnlace(fb, web({ [fb]: salta(`/login/?next=${encodeURIComponent(real)}`) })), real);
});

test('lee og:url si no hay redirección', async () => {
  const html = '<meta property="og:url" content="https://www.instagram.com/p/XYZ123/?a=1&amp;b=2" />';
  assert.equal(await seguirEnlace(corto, web({ [corto]: new Response(html) })), 'https://www.instagram.com/p/XYZ123/?a=1&b=2');
});

test('nunca sale de Instagram y Facebook', async () => {
  for (const mala of ['http://169.254.169.254/', 'https://ejemplo.com/', 'https://instagram.com.ejemplo.com/']) {
    assert.equal(await seguirEnlace(corto, web({ [corto]: salta(mala) })), null);
  }
  for (const mala of ['http://instagram.com/share/a', 'https://a@instagram.com/share/a', 'https://instagram.com:8443/share/a', 'x']) {
    assert.equal(urlPermitida(mala), null);
  }
});

test('no se queda en un bucle ni inventa resultados', async () => {
  assert.equal(await seguirEnlace(corto, async () => salta(corto)), null);
  assert.equal(await seguirEnlace(corto, async () => new Response('', { status: 404 })), null);
});
