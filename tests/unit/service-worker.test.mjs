import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL('../../web/sw.js', import.meta.url), 'utf8');
const scope = 'https://glass.test/app/';

function navigate({ fetch, cached }) {
  let handleFetch;
  runInNewContext(source, {
    URL,
    fetch,
    caches: { open: async () => ({ match: async () => cached, put: async () => {} }) },
    setTimeout: queueMicrotask,
    self: {
      location: { origin: new URL(scope).origin },
      registration: { scope },
      addEventListener(type, handler) {
        if (type === 'fetch') handleFetch = handler;
      },
    },
  });
  let response;
  handleFetch({
    request: { method: 'GET', mode: 'navigate', url: scope },
    respondWith(value) { response = value; },
  });
  return response;
}

test('an uncached navigation waits for a network response beyond the cache deadline', async () => {
  const page = new Response('fresh viewer');
  const fetch = () => new Promise((resolve) => setImmediate(resolve, page));
  assert.equal(await navigate({ fetch }), page);
});

test('a cached navigation opens the saved viewer when the network stalls', async () => {
  const cached = new Response('saved viewer');
  const fetch = () => new Promise(() => {});
  assert.equal(await navigate({ fetch, cached }), cached);
});
