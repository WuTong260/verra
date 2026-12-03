import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createPush } from '../../web/push.js';

test('notifications: an earlier host\'s welcome, answered late, leaves the later one\'s subscription', async () => {
  let release;
  const getting = new Promise((r) => { release = r; });
  let unsubscribed = 0;
  const sub = {
    endpoint: 'https://push/1',
    options: { applicationServerKey: Uint8Array.from([1, 2, 3]).buffer },
    toJSON: () => ({ endpoint: 'https://push/1', keys: { p256dh: 'p', auth: 'a' } }),
    unsubscribe: async () => { unsubscribed++; },
  };
  const registration = { pushManager: { getSubscription: async () => { await getting; return sub; } } };
  Object.defineProperty(globalThis.navigator, 'serviceWorker', { value: { register: async () => registration }, configurable: true });
  globalThis.window = { PushManager: class {}, Notification: class {} };
  globalThis.Notification = { permission: 'granted' };
  globalThis.matchMedia = () => ({ matches: false });
  const sent = [];
  const push = createPush({ control: (m) => sent.push(m), log() {}, toast() {}, url: 'https://x/' });
  // base64url of [1, 2, 3]: the key the subscription was made for.
  const stale = push.connected({ key: 'other-key', isOwner: true });
  const latest = push.connected({ key: 'AQID', isOwner: true });
  release();
  await Promise.all([stale, latest]);
  assert.equal(unsubscribed, 0);
  assert.equal(sent.filter((m) => m.t === 'pushSubscribe').length, 1);
  assert.equal(push.state, 'on');
});
