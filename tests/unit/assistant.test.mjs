import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { startAssistantServer } from "../../assistant/server.mjs";
import { encodeQrMatrix, renderQrSvg } from "../../assistant/qr.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..", "..");

async function jsonReq(baseUrl, method, route, { token, body } = {}) {
  const headers = {};
  if (token) headers["X-Verra-Token"] = token;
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
