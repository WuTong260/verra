import { hostsOnline } from './introducer.js';
export { Introducer } from './introducer.js';

const HOST_ID = /^[A-Za-z0-9_-]{22}$/;
const HOST_KEY = /^[A-Za-z0-9_-]{87}$/;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;

    if (path === '/signal/online' && request.method === 'GET') {
      const ids = [...new Set((url.searchParams.get('ids') ?? '').split(','))]
        .filter((id) => HOST_ID.test(id)).slice(0, 32);
      return Response.json({ online: await hostsOnline(env, ids) }, {
        headers: { 'cache-control': 'no-store' },
      });
    }

    const signal = path.match(/^\/signal\/(host|connect)\/([A-Za-z0-9_-]{22})$/);
    if (signal) {
      if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
        return new Response('Expected a WebSocket', { status: 426 });
      }
      const [, kind, id] = signal;
      const target = new URL('https://introducer/');
      target.searchParams.set('id', id);
      target.searchParams.set('role', kind === 'host' ? 'host' : 'client');
      const headers = new Headers(request.headers);
      headers.set('X-Client-IP', request.headers.get('CF-Connecting-IP') ?? '');
      return env.INTRODUCER.get(env.INTRODUCER.idFromName(id)).fetch(new Request(target, { headers }));
    }

    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response(null, { status: 405, headers: { allow: 'GET, HEAD' } });
    }
    if (path === '/' || path === '/app') {
      url.pathname = '/app/';
      return Response.redirect(url, 302);
    }
    if (!path.startsWith('/app/')) {
      return new Response('未找到页面', { status: 404 });
    }

    const key = url.searchParams.get('r') ?? '';
    const isEntry = path === '/app/' || path === '/app/manifest.webmanifest';
    if (!isEntry || !HOST_KEY.test(key) || request.method === 'HEAD') {
      if (path !== '/app/') return env.ASSETS.fetch(request);
      url.pathname = '/app/index.html';
      return env.ASSETS.fetch(new Request(url, request));
    }

    url.search = '';
    if (path === '/app/') url.pathname = '/app/index.html';
    const asset = await env.ASSETS.fetch(new Request(url, request));
    if (!asset.ok) return asset;

    const headers = new Headers(asset.headers);
    headers.set('cache-control', 'no-store');
    headers.delete('content-length');
    headers.delete('etag');
    if (path === '/app/') {
      const html = (await asset.text()).replace(
        'href="manifest.webmanifest"',
        `href="manifest.webmanifest?r=${key}"`,
      );
      return new Response(html, { headers });
    }
    const manifest = await asset.json();
    manifest.id = manifest.start_url = `/app/?r=${key}`;
    headers.set('content-type', 'application/manifest+json; charset=utf-8');
    return new Response(JSON.stringify(manifest), { headers });
  },
};
