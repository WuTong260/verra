import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { startAssistantServer, maskTurnKeyId, verifyCloudflareTurnCredentials } from "../../assistant/server.mjs";
import { encodeQrMatrix, renderQrSvg } from "../../assistant/qr.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..", "..");

async function jsonReq(baseUrl, method, route, { token, body, lang } = {}) {
  const headers = {};
  if (token) headers["X-Verra-Token"] = token;
  if (lang) headers["X-Verra-Lang"] = lang;
  if (body !== undefined) headers["Content-Type"] = "application/json";
  const res = await fetch(`${baseUrl}${route}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const data = await res.json();
  return { status: res.status, data };
}

test("QR encoder produces valid SVG for short and long Verra pairing URLs", () => {
  const url = `https://verra-demo.example.workers.dev/app/?r=B${"A".repeat(86)}#l=${"a".repeat(32)}`;
  const mat = encodeQrMatrix(url);
  assert.ok(mat.version >= 7 && mat.version <= 12);
  assert.equal(mat.modules.length, mat.size);
  const svg = renderQrSvg(url);
  assert.ok(svg.startsWith("<svg "));
  assert.ok(svg.includes("</svg>"));
  assert.ok(svg.includes("<path d=\"M"));
});

test("Setup Assistant full lifecycle in isolated --sandbox mode", async () => {
  const sandboxDir = fs.mkdtempSync(path.join(os.tmpdir(), "verra-assistant-e2e-"));
  const { server, url, token } = await startAssistantServer({
    rootDir: REPO_ROOT,
    sandboxDir,
    port: 0,
  });

  try {
    // 1. Static frontend assets & CSRF token injection
    const htmlRes = await fetch(`${url}/`);
    assert.equal(htmlRes.status, 200);
    const html = await htmlRes.text();
    assert.ok(html.includes(token), "index.html must contain injected CSRF token");
    assert.ok(!html.includes("__VERRA_CSRF_TOKEN__"));

    const cssRes = await fetch(`${url}/style.css`);
    assert.equal(cssRes.status, 200);
    const jsRes = await fetch(`${url}/app.js`);
    assert.equal(jsRes.status, 200);

    // 2. CSRF rejection when token missing or wrong
    const badCsrf = await jsonReq(url, "POST", "/api/install-mac", { body: {} });
    assert.equal(badCsrf.status, 403);

    // 3. Initial sandbox state
    const s0 = await jsonReq(url, "GET", "/api/state");
    assert.equal(s0.status, 200);
    assert.equal(s0.data.mode, "sandbox");
    assert.equal(s0.data.mac.installed, false);
    assert.equal(s0.data.relay.healthy, false);
    assert.equal(s0.data.assets.relayBundled, true);

    // 4. Step 1: reject invalid worker name, deploy valid worker via loopback probe
    const badName = await jsonReq(url, "POST", "/api/cloudflare/deploy", {
      token,
      body: { workerName: "Bad Name!" },
    });
    assert.equal(badName.status, 400);

    const dep = await jsonReq(url, "POST", "/api/cloudflare/deploy", {
      token,
      body: { workerName: "verra-demo" },
    });
    assert.equal(dep.status, 200);
    assert.equal(dep.data.ok, true);
    assert.equal(dep.data.probe.ok, true);
    assert.ok(fs.existsSync(path.join(sandboxDir, "AppSupport", "Verra", "settings.json")));

    // Reject non-HTTPS custom domain (non-loopback)
    const badDomain = await jsonReq(url, "POST", "/api/cloudflare/custom-domain", {
      token,
      body: { url: "http://example.com" },
    });
    assert.equal(badDomain.status, 400);

    // Accept valid reachable loopback custom domain in sandbox
    const okDomain = await jsonReq(url, "POST", "/api/cloudflare/custom-domain", {
      token,
      body: { url: `${url}/mock-relay` },
    });
    assert.equal(okDomain.status, 200);
    assert.equal(okDomain.data.ok, true);

    // 5. Step 2: install Mac app, open settings links, grant permissions, start host
    const inst = await jsonReq(url, "POST", "/api/install-mac", { token, body: {} });
    assert.equal(inst.status, 200);
    assert.ok(fs.existsSync(path.join(sandboxDir, "Applications", "Verra.app", "Contents", "MacOS", "verra-host")));

    const openRes = await jsonReq(url, "POST", "/api/open-settings", {
      token,
      body: { target: "cloudflare_signup" },
    });
    assert.equal(openRes.status, 200);
    assert.ok(openRes.data.uri.includes("dash.cloudflare.com"));

    await jsonReq(url, "POST", "/api/sandbox/simulate", { token, body: { action: "grant_screen" } });
    await jsonReq(url, "POST", "/api/sandbox/simulate", { token, body: { action: "grant_accessibility" } });
    const startRes = await jsonReq(url, "POST", "/api/host/start", { token, body: { autostart: true } });
    assert.equal(startRes.status, 200);
    assert.equal(startRes.data.permissions.capturing, true);
    assert.equal(startRes.data.permissions.remote, "ready");

    // 6. Step 3: generate QR pairing link, export unsigned IPA (if present), setup autorenew
    const pair = await jsonReq(url, "POST", "/api/pairing/create", { token, body: {} });
    assert.equal(pair.status, 200);
    assert.ok(pair.data.url.includes("/app/?r="));
    assert.ok(pair.data.url.includes("#l="));
    assert.ok(pair.data.qrSvg.startsWith("<svg "));

    if (s0.data.assets.ipaPath) {
      const exp = await jsonReq(url, "POST", "/api/ipad/reveal-ipa", { token, body: {} });
      assert.equal(exp.status, 200);
      assert.ok(fs.existsSync(exp.data.exportedPath));
      assert.equal(exp.data.sizeBytes, s0.data.assets.ipaSizeBytes);
    }

    const ar = await jsonReq(url, "POST", "/api/ipad/setup-autorenew", { token, body: {} });
    assert.equal(ar.status, 200);
    assert.ok(fs.existsSync(path.join(sandboxDir, "LaunchAgents", "com.verra.ipad.autorenew.plist")));

    // Simulate iPad pairing & verify state
    await jsonReq(url, "POST", "/api/sandbox/simulate", { token, body: { action: "simulate_ipad_connect" } });
    const sPaired = await jsonReq(url, "GET", "/api/state");
    assert.equal(sPaired.data.pairing.devices.length, 1);

    // 7. Step 4: revoke device, cleanup temp cache, reset sandbox
    const devId = sPaired.data.pairing.devices[0].id;
    const rev = await jsonReq(url, "POST", "/api/pairing/revoke", { token, body: { id: devId } });
    assert.equal(rev.status, 200);
    const sAfterRev = await jsonReq(url, "GET", "/api/state");
    assert.equal(sAfterRev.data.pairing.devices.length, 0);

    const clean = await jsonReq(url, "POST", "/api/cleanup-cache", { token, body: {} });
    assert.equal(clean.status, 200);

    const reset = await jsonReq(url, "POST", "/api/sandbox/simulate", { token, body: { action: "reset" } });
    assert.equal(reset.status, 200);
    const sReset = await jsonReq(url, "GET", "/api/state");
    assert.equal(sReset.data.mac.installed, false);
  } finally {
    await new Promise((r) => server.close(r));
    fs.rmSync(sandboxDir, { recursive: true, force: true });
  }
});

test("TURN configuration lifecycle in --sandbox: save, masked state, zero plaintext token on disk, clear, and bilingual errors", async () => {
  assert.equal(maskTurnKeyId("abcd1234efgh5678"), "abcd...5678");
  assert.equal(maskTurnKeyId("123456"), "12...56");
  assert.equal(maskTurnKeyId(""), "");

  const sandboxDir = fs.mkdtempSync(path.join(os.tmpdir(), "verra-assistant-turn-"));
  const { server, url, token } = await startAssistantServer({
    rootDir: REPO_ROOT,
    sandboxDir,
    port: 0,
  });

  try {
    // 1. Initial TURN state is disabled and does not block normal state
    const s0 = await jsonReq(url, "GET", "/api/state", { lang: "zh" });
    assert.equal(s0.status, 200);
    assert.equal(s0.data.relay.turnEnabled, false);
    assert.equal(s0.data.relay.turnKeyIdMasked, "");

    const g0 = await jsonReq(url, "GET", "/api/cloudflare/turn", { lang: "zh" });
    assert.equal(g0.status, 200);
    assert.equal(g0.data.turnEnabled, false);

    // 2. Bilingual error validation (invalid action / invalid credentials / timeout)
    const badActZh = await jsonReq(url, "POST", "/api/cloudflare/turn", {
      token,
      lang: "zh",
      body: { action: "invalid" },
    });
    assert.equal(badActZh.status, 400);
    assert.match(badActZh.data.error, /不支持/);

    const badActEn = await jsonReq(url, "POST", "/api/cloudflare/turn", {
      token,
      lang: "en",
      body: { action: "invalid" },
    });
    assert.equal(badActEn.status, 400);
    assert.match(badActEn.data.error, /Unsupported TURN action/);

    const auth401Zh = await jsonReq(url, "POST", "/api/cloudflare/turn", {
      token,
      lang: "zh",
      body: {
        action: "save",
        workerName: "verra-turn",
        turnKeyId: "abcd1234efgh5678",
        turnApiToken: "SANDBOX_INVALID_401",
      },
    });
    assert.equal(auth401Zh.status, 400);
    assert.match(auth401Zh.data.error, /HTTP 401/);

    const timeoutEn = await jsonReq(url, "POST", "/api/cloudflare/turn", {
      token,
      lang: "en",
      body: {
        action: "save",
        workerName: "verra-turn",
        turnKeyId: "abcd1234efgh5678",
        turnApiToken: "SANDBOX_TIMEOUT",
      },
    });
    assert.equal(timeoutEn.status, 400);
    assert.match(timeoutEn.data.error, /Timed out/i);

    // 3. Save valid TURN config in sandbox (ZH) and check masked state + zero plaintext leakage
    const secretToken = "super-secret-cf-turn-token-9999";
    const fullKeyId = "abcd1234efgh5678";
    const savedZh = await jsonReq(url, "POST", "/api/cloudflare/turn", {
      token,
      lang: "zh",
      body: {
        action: "save",
        workerName: "verra-turn",
        turnKeyId: fullKeyId,
        turnApiToken: secretToken,
      },
    });
    assert.equal(savedZh.status, 200);
    assert.equal(savedZh.data.ok, true);
    assert.equal(savedZh.data.turnEnabled, true);
    assert.equal(savedZh.data.turnKeyIdMasked, "abcd...5678");
    assert.match(savedZh.data.message, /免费 TURN/);

    // Verify /api/state reflects masked TURN state and never leaks plaintext token or full Key ID
    const s1 = await jsonReq(url, "GET", "/api/state", { lang: "en" });
    assert.equal(s1.status, 200);
    assert.equal(s1.data.relay.turnEnabled, true);
    assert.equal(s1.data.relay.turnKeyIdMasked, "abcd...5678");
    const serializedState = JSON.stringify(s1.data);
    assert.ok(!serializedState.includes(secretToken), "API state/logs must never contain plaintext turnApiToken");
    assert.ok(!serializedState.includes(fullKeyId), "API state/logs must never expose unmasked turnKeyId");

    const diskState = fs.readFileSync(path.join(sandboxDir, "sandbox-state.json"), "utf8");
    assert.ok(!diskState.includes(secretToken), "Disk state must never persist plaintext turnApiToken");
    assert.ok(!diskState.includes(fullKeyId), "Disk state must never persist unmasked turnKeyId");
    assert.ok(diskState.includes("abcd...5678"));

    // 4. Clear TURN config (EN)
    const clearedEn = await jsonReq(url, "POST", "/api/cloudflare/turn", {
      token,
      lang: "en",
      body: {
        action: "clear",
        workerName: "verra-turn",
      },
    });
    assert.equal(clearedEn.status, 200);
    assert.equal(clearedEn.data.ok, true);
    assert.equal(clearedEn.data.turnEnabled, false);
    assert.equal(clearedEn.data.turnKeyIdMasked, "");
    assert.match(clearedEn.data.message, /Disabled and cleared TURN/);

    const s2 = await jsonReq(url, "GET", "/api/state", { lang: "en" });
    assert.equal(s2.data.relay.turnEnabled, false);
    assert.equal(s2.data.relay.turnKeyIdMasked, "");

    // 5. Frontend HTML includes collapsed TURN card & i18n dictionary has matching EN/ZH keys
    const html = await (await fetch(`${url}/`)).text();
    assert.ok(html.includes('id="turn-panel"'));
    assert.ok(!html.includes('<details id="turn-panel" class="turn-card" open'));
    assert.ok(html.includes('id="turn-api-token" class="input" type="password"'));

    // Open Cloudflare TURN dashboard target works
    const openTurn = await jsonReq(url, "POST", "/api/open-settings", {
      token,
      body: { target: "cloudflare_turn" },
    });
    assert.equal(openTurn.status, 200);
    assert.ok(openTurn.data.uri.includes("dash.cloudflare.com"));
  } finally {
    await new Promise((r) => server.close(r));
    fs.rmSync(sandboxDir, { recursive: true, force: true });
  }
});

test("verifyCloudflareTurnCredentials distinguishes valid turn:, 401/403, missing turn:, and timeout", async () => {
  // Valid response with turn: URL
  const ok = await verifyCloudflareTurnCredentials("key12345678", "tok12345678", {
    fetchImpl: async (endpoint, init) => {
      assert.match(endpoint, /rtc\.live\.cloudflare\.com\/v1\/turn\/keys\/key12345678\/credentials\/generate-ice-servers/);
      assert.equal(init.method, "POST");
      assert.equal(init.headers.Authorization, "Bearer tok12345678");
      assert.equal(init.body, JSON.stringify({ ttl: 3600 }));
      return new Response(JSON.stringify({
        iceServers: [{ urls: ["stun:stun.cloudflare.com:3478", "turn:turn.cloudflare.com:3478?transport=udp"], username: "u", credential: "c" }],
      }), { status: 200 });
    },
  });
  assert.equal(ok.ok, true);

  // 401 credential failure
  await assert.rejects(
    verifyCloudflareTurnCredentials("key12345678", "badtok12345", {
      fetchImpl: async () => new Response("Unauthorized", { status: 401 }),
    }),
    /401/
  );

  // 200 OK but no turn: URL
  await assert.rejects(
    verifyCloudflareTurnCredentials("key12345678", "tok12345678", {
      fetchImpl: async () => new Response(JSON.stringify({ iceServers: [{ urls: ["stun:stun.cloudflare.com:3478"] }] }), { status: 200 }),
    }),
    /turn:/i
  );

  // AbortError timeout
  await assert.rejects(
    verifyCloudflareTurnCredentials("key12345678", "tok12345678", {
      fetchImpl: async () => {
        const e = new Error("Aborted");
        e.name = "AbortError";
        throw e;
      },
    }),
    /超时|Timed out/i
  );
});
