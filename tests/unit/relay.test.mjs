import { registerHooks } from 'node:module';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const hooks = registerHooks({
  resolve(specifier, context, next) {
    if (specifier === 'cloudflare:workers') {
      return { url: 'data:text/javascript,export class DurableObject {}', shortCircuit: true };
    }
    return next(specifier, context);
  },
});
const { default: worker, Introducer } = await import('../../relay/src/worker.js');
hooks.deregister();

const origin = 'https://relay.example';
const key = 'A'.repeat(87);
const id = 'B'.repeat(22);
const assetRequests = [];
const assets = {
  async fetch(request) {
    const path = new URL(request.url).pathname;
    assetRequests.push(path);
    if (path === '/app/index.html') {
      return new Response('<link rel="manifest" href="manifest.webmanifest">', {
        headers: { 'content-type': 'text/html' },
      });
    }
    if (path === '/app/manifest.webmanifest') {
      return Response.json({ id: './', start_url: './', name: '澄镜' });
    }
    return new Response(null, { status: 404 });
  },
};

test('relay serves the pairing page and a per-host PWA manifest', async () => {
  const env = { ASSETS: assets };
  const root = await worker.fetch(new Request(origin), env);
  assert.equal(root.headers.get('location'), origin + '/app/');
  const html = await worker.fetch(new Request(origin + '/app/?r=' + key), env);
  assert.equal(html.status, 200);
  assert.equal(html.headers.get('cache-control'), 'no-store');
  assert.match(await html.text(), new RegExp('manifest.webmanifest\\?r=' + key));
  const manifest = await worker.fetch(new Request(origin + '/app/manifest.webmanifest?r=' + key), env);
  assert.equal(manifest.status, 200);
  assert.match(manifest.headers.get('content-type'), /application\/manifest\+json/);
  const data = await manifest.json();
  assert.equal(data.id, '/app/?r=' + key);
  assert.equal(data.start_url, data.id);
  assert.deepEqual(assetRequests.slice(-2), ['/app/index.html', '/app/manifest.webmanifest']);
});

test('relay exposes only valid signaling upgrades and excludes administrative routes', async () => {
  let routed;
  const env = { ASSETS: assets, INTRODUCER: {
    idFromName: (name) => name,
    get(name) {
      assert.equal(name, id);
      return { fetch: (request) => { routed = request; return new Response('proxied'); } };
    },
  } };
  assert.equal((await worker.fetch(new Request(origin + '/signal/connect/' + id), env)).status, 426);
  const reply = await worker.fetch(new Request(origin + '/signal/connect/' + id, {
    headers: { upgrade: 'websocket', 'cf-connecting-ip': '192.0.2.10', 'x-client-ip': 'invalid' },
  }), env);
  assert.equal(await reply.text(), 'proxied');
  assert.equal(new URL(routed.url).searchParams.get('role'), 'client');
  assert.equal(routed.headers.get('x-client-ip'), '192.0.2.10');
  assert.equal((await worker.fetch(new Request(origin + '/api/account'), env)).status, 404);
});

test('introducer ignores malformed messages and rejects unsigned hosts', async () => {
  const introducer = Object.create(Introducer.prototype);
  let closed;
  const socket = {
    deserializeAttachment: () => ({ role: 'host', hostId: id, nonce: 'nonce' }),
    close: (code) => { closed = code; },
  };
  await introducer.webSocketMessage(socket, 'null');
  assert.equal(closed, undefined);
  await introducer.webSocketMessage(socket, '{"t":"auth","key":"invalid","sig":"invalid"}');
  assert.equal(closed, 4001);
});
