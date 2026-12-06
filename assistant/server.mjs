#!/usr/bin/env node
/**
 * 澄镜 Verra 本机图形化安装助手服务（零第三方依赖 Node.js ES Module）
 * - 默认运行在 127.0.0.1（随机或指定端口），所有写操作强制校验会话 CSRF Token
 * - 支持 --sandbox <dir> 全封闭隔离模式，绝不触碰宿主机 /Applications/Verra.app、
 *   ~/Library/Application Support/Verra、LaunchAgents 或真实 Cloudflare 账号
 */

import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import crypto from "node:crypto";
import { spawn, execFile } from "node:child_process";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { renderQrSvg } from "./qr.mjs";

const execFileAsync = promisify(execFile);
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PUBLIC_DIR = path.join(__dirname, "public");
const DEFAULT_ROOT = path.resolve(__dirname, "..");

const WORKER_NAME_RE = /^[a-z][a-z0-9-]{0,62}$/;
const TURN_KEY_ID_RE = /^[A-Za-z0-9_-]{6,128}$/;
const SETTINGS_TARGETS = {
  screen: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
  accessibility: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
  cloudflare_signup: "https://dash.cloudflare.com/sign-up/workers-and-pages",
  cloudflare_workers: "https://dash.cloudflare.com/?to=/:account/workers-and-pages",
  cloudflare_turn: "https://dash.cloudflare.com/?to=/:account/calls",
  sideloadly: "https://sideloadly.io",
  altstore: "https://altstore.io",
  sidestore: "https://sidestore.io",
  xcode_appstore: "macappstore://apps.apple.com/app/id497799835",
  open_xcode: "app:Xcode",
};

function parseArgs(argv) {
  const opts = {
    port: 0,
    sandboxDir: "",
    rootDir: DEFAULT_ROOT,
    noOpen: false,
    exitOnStdinEof: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--port" && argv[i + 1]) {
      opts.port = Number(argv[++i]) || 0;
    } else if (a === "--sandbox" && argv[i + 1]) {
      opts.sandboxDir = path.resolve(argv[++i]);
    } else if (a === "--root" && argv[i + 1]) {
      opts.rootDir = path.resolve(argv[++i]);
    } else if (a === "--no-open") {
      opts.noOpen = true;
    } else if (a === "--exit-on-stdin-eof") {
      opts.exitOnStdinEof = true;
    }
  }
  return opts;
}

function readJsonSafe(filePath, fallback = null) {
  try {
    return JSON.parse(fs.readFileSync(filePath, "utf8"));
  } catch {
    return fallback;
  }
}

function writeJsonAtomic(filePath, obj) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  const tmp = `${filePath}.tmp.${process.pid}`;
  fs.writeFileSync(tmp, JSON.stringify(obj, null, 2) + "\n", "utf8");
  fs.renameSync(tmp, filePath);
}

function findFirstMatch(dir, prefix, suffix) {
  try {
    const entries = fs.readdirSync(dir).sort().reverse();
    for (const name of entries) {
      if (name.startsWith(prefix) && name.endsWith(suffix)) {
        return path.join(dir, name);
      }
    }
  } catch {}
  return null;
}

let activeServerLang = /^zh/i.test(process.env.VERRA_LANG || process.env.LANG || "") ? "zh" : "en";
function L(zh, en) {
  return activeServerLang === "zh" ? zh : en;
}

function normalizeRelayUrl(input, allowLoopback = false) {
  const raw = String(input || "").trim().replace(/\/+$/, "");
  let parsed;
  try {
    parsed = new URL(raw);
  } catch {
    throw new Error(L("中继地址格式无效，请输入完整的 https:// 网址", "Invalid relay URL. Please enter a full https:// URL."));
  }
  const isLoopback = parsed.hostname === "127.0.0.1" || parsed.hostname === "localhost";
  if (parsed.protocol !== "https:" && !(allowLoopback && parsed.protocol === "http:" && isLoopback)) {
    throw new Error(L("中继地址必须使用 https:// 协议", "Relay URL must use https://."));
  }
  // Strip trailing /app if user pasted the app page URL instead of origin
  let cleanPath = parsed.pathname.replace(/\/+$/, "");
  if (cleanPath.endsWith("/app")) {
    cleanPath = cleanPath.slice(0, -4);
  }
  return `${parsed.origin}${cleanPath}`;
}

async function probeRelayHealth(relayUrl) {
  const target = `${relayUrl.replace(/\/+$/, "")}/app/`;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  try {
    const res = await fetch(target, {
      method: "GET",
      redirect: "follow",
      signal: controller.signal,
      headers: { "User-Agent": "VerraSetupAssistant/1.0" },
    });
    const text = await res.text();
    const looksLikeVerra = res.ok && (text.includes("澄镜") || text.includes("Verra") || text.includes("manifest.webmanifest"));
    return {
      ok: looksLikeVerra,
      status: res.status,
      url: target,
      detail: looksLikeVerra
        ? L("HTTP 200，网页与清单响应正常", "HTTP 200, web client & manifest reachable")
        : L(`HTTP ${res.status}（内容不匹配澄镜前端）`, `HTTP ${res.status} (response does not match Verra web app)`),
    };
  } catch (err) {
    return {
      ok: false,
      status: 0,
      url: target,
      detail: err?.name === "AbortError"
        ? L("连接超时（若使用 workers.dev，国内请先开启代理/VPN）", "Connection timed out (in Mainland China, keep VPN/proxy on for workers.dev)")
        : String(err?.message || err),
    };
  } finally {
    clearTimeout(timer);
  }
}

export function maskTurnKeyId(keyId) {
  const s = String(keyId || "").trim();
  if (!s) return "";
  if (s.length <= 8) return `${s.slice(0, 2)}...${s.slice(-2)}`;
  return `${s.slice(0, 4)}...${s.slice(-4)}`;
}

function hasTurnIceUrl(payload) {
  const raw = payload?.iceServers;
  const list = Array.isArray(raw) ? raw : raw ? [raw] : [];
  return list.some((entry) =>
    [].concat(entry?.urls ?? []).some((u) => /^turns?:/i.test(String(u)))
  );
}

export async function verifyCloudflareTurnCredentials(turnKeyId, turnApiToken, { fetchImpl = fetch, timeoutMs = 10000 } = {}) {
  const endpoint = `https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(turnKeyId)}/credentials/generate-ice-servers`;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  let res;
  try {
    res = await fetchImpl(endpoint, {
      method: "POST",
      signal: controller.signal,
      headers: {
        Authorization: `Bearer ${turnApiToken}`,
        "Content-Type": "application/json",
        "User-Agent": "VerraSetupAssistant/1.0",
      },
      body: JSON.stringify({ ttl: 3600 }),
    });
  } catch (err) {
    if (err?.name === "AbortError") {
      throw new Error(L(
        "验证 Cloudflare TURN 凭证超时，请检查网络连接（国内请确认代理/VPN 已开启）",
        "Timed out verifying Cloudflare TURN credentials. Check your network (enable VPN/proxy in Mainland China)."
      ));
    }
    throw new Error(L(
      "无法连接 Cloudflare TURN 验证接口，请检查网络或代理/VPN 后重试",
      "Unable to reach Cloudflare TURN API. Check your network or VPN/proxy and try again."
    ));
  } finally {
    clearTimeout(timer);
  }

  if (res.status === 401 || res.status === 403) {
    throw new Error(L(
      `TURN 凭证无效（HTTP ${res.status}），请检查 TURN Key ID 与 API Token 是否填写正确`,
      `Invalid TURN credentials (HTTP ${res.status}). Please double-check your TURN Key ID and API Token.`
    ));
  }
  if (res.status === 404) {
    throw new Error(L(
      "未找到对应的 TURN Key ID（HTTP 404），请确认 Key ID 来自 Cloudflare Realtime / Calls",
      "TURN Key ID not found (HTTP 404). Confirm the Key ID from Cloudflare Realtime / Calls."
    ));
  }
  if (!res.ok) {
    throw new Error(L(
      `Cloudflare TURN 验证失败（HTTP ${res.status}），请稍后重试`,
      `Cloudflare TURN verification failed (HTTP ${res.status}). Please try again.`
    ));
  }

  let data = null;
  try {
    data = await res.json();
  } catch {
    data = null;
  }
  if (!hasTurnIceUrl(data)) {
    throw new Error(L(
      "Cloudflare 未返回有效的 turn: 中继地址，请确认该 Key 已在 Realtime / Calls 中启用",
      "Cloudflare did not return a valid turn: server URL. Confirm this key is active in Realtime / Calls."
    ));
  }
  return { ok: true };
}

function runCommand(cmd, args, { cwd, env, onLine, timeoutMs = 180000, stdinText } = {}) {
  return new Promise((resolve, reject) => {
    const useStdin = stdinText !== undefined;
    const child = spawn(cmd, args, {
      cwd,
      env: { ...process.env, ...env },
      stdio: [useStdin ? "pipe" : "ignore", "pipe", "pipe"],
    });
    if (useStdin && child.stdin) {
      child.stdin.on("error", () => {});
      child.stdin.end(String(stdinText));
    }
    let stdout = "";
    let stderr = "";
    let finished = false;
    const timer = setTimeout(() => {
      if (!finished) {
        child.kill("SIGTERM");
        reject(new Error(L(`命令超时 (${Math.round(timeoutMs / 1000)}s): ${cmd}`, `Command timed out (${Math.round(timeoutMs / 1000)}s): ${cmd}`)));
      }
    }, timeoutMs);

    const feed = (chunk, isErr) => {
      const text = chunk.toString("utf8");
      if (isErr) stderr += text;
      else stdout += text;
      if (onLine) {
        for (const line of text.split(/\r?\n/)) {
          if (line.trim()) onLine(line);
        }
      }
    };
    child.stdout.on("data", (d) => feed(d, false));
    child.stderr.on("data", (d) => feed(d, true));
    child.on("error", (err) => {
      clearTimeout(timer);
      finished = true;
      reject(err);
    });
    child.on("close", (code) => {
      clearTimeout(timer);
      finished = true;
      resolve({ code: code ?? 1, stdout, stderr });
    });
  });
}

export function createAssistantContext({ rootDir = DEFAULT_ROOT, sandboxDir = "" } = {}) {
  const isSandbox = Boolean(sandboxDir);
  const distDir = path.join(rootDir, "dist");
  const relayDir = path.join(rootDir, "relay");
  const webDir = path.join(rootDir, "web");
  const iosDir = path.join(rootDir, "ios");

  const paths = isSandbox
    ? {
        applicationsDir: path.join(sandboxDir, "Applications"),
        appSupportDir: path.join(sandboxDir, "AppSupport", "Verra"),
        launchAgentsDir: path.join(sandboxDir, "LaunchAgents"),
        tempCacheDir: path.join(sandboxDir, "Caches", "VerraSetup"),
        downloadsDir: path.join(sandboxDir, "Downloads"),
        sandboxStateFile: path.join(sandboxDir, "sandbox-state.json"),
        assistantStateFile: "",
      }
    : {
        applicationsDir: "/Applications",
        appSupportDir: path.join(os.homedir(), "Library", "Application Support", "Verra"),
        launchAgentsDir: path.join(os.homedir(), "Library", "LaunchAgents"),
        tempCacheDir: path.join(os.homedir(), "Library", "Caches", "VerraSetup"),
        downloadsDir: path.join(os.homedir(), "Downloads"),
        sandboxStateFile: "",
        assistantStateFile: path.join(os.homedir(), "Library", "Application Support", "Verra", "assistant-state.json"),
      };

  if (isSandbox) {
    for (const d of [
      paths.applicationsDir,
      paths.appSupportDir,
      paths.launchAgentsDir,
      paths.tempCacheDir,
      paths.downloadsDir,
    ]) {
      fs.mkdirSync(d, { recursive: true });
    }
  }

  let serverPort = 0;
  let activePairing = null;
  let lastOpenedTarget = null;
  let taskState = {
    running: false,
    kind: null,
    status: "idle",
    message: "",
    oauthUrl: null,
    logs: [],
    updatedAt: null,
  };

  function appendLog(line) {
    const clean = String(line).replace(/\u001b\[[0-9;]*m/g, "").trim();
    if (!clean) return;
    const stamp = new Date().toTimeString().slice(0, 8);
    taskState.logs.push(`[${stamp}] ${clean}`);
    if (taskState.logs.length > 120) {
      taskState.logs = taskState.logs.slice(-120);
    }
    const oauthMatch = clean.match(/https:\/\/dash\.cloudflare\.com\/oauth2\/[^\s]+/);
    if (oauthMatch) {
      taskState.oauthUrl = oauthMatch[0];
    }
    taskState.updatedAt = new Date().toISOString();
  }

  function defaultSandboxState() {
    return {
      macInstalled: false,
      hostRunning: false,
      autostart: false,
      relayUrl: "",
      relayHealthy: false,
      workerName: "verra",
      turnEnabled: false,
      turnKeyIdMasked: "",
      permissions: {
        screen_recording: false,
        accessibility: false,
        capturing: false,
        remote: "off",
      },
      pairedDevices: [],
      autorenewConfigured: false,
      hostPublicKey: "B" + "A".repeat(86),
    };
  }

  function getSandboxState() {
    const loaded = readJsonSafe(paths.sandboxStateFile);
    if (loaded) return loaded;
    const fresh = defaultSandboxState();
    writeJsonAtomic(paths.sandboxStateFile, fresh);
    return fresh;
  }

  function saveSandboxState(next) {
    writeJsonAtomic(paths.sandboxStateFile, next);
    return next;
  }

  function getAssistantMeta() {
    if (isSandbox) {
      const sb = getSandboxState();
      return {
        workerName: sb.workerName || "verra",
        turnEnabled: Boolean(sb.turnEnabled),
        turnKeyIdMasked: String(sb.turnKeyIdMasked || ""),
      };
    }
    const loaded = readJsonSafe(paths.assistantStateFile, {}) || {};
    return {
      workerName: typeof loaded.workerName === "string" && WORKER_NAME_RE.test(loaded.workerName) ? loaded.workerName : "verra",
      turnEnabled: Boolean(loaded.turnEnabled),
      turnKeyIdMasked: typeof loaded.turnKeyIdMasked === "string" ? loaded.turnKeyIdMasked : "",
    };
  }

  function saveAssistantMeta(patch) {
    const prev = getAssistantMeta();
    const next = {
      workerName: typeof patch.workerName === "string" && WORKER_NAME_RE.test(patch.workerName) ? patch.workerName : prev.workerName,
      turnEnabled: patch.turnEnabled !== undefined ? Boolean(patch.turnEnabled) : prev.turnEnabled,
      turnKeyIdMasked: patch.turnKeyIdMasked !== undefined ? String(patch.turnKeyIdMasked || "") : prev.turnKeyIdMasked,
    };
    if (isSandbox) {
      const sb = getSandboxState();
      sb.workerName = next.workerName;
      sb.turnEnabled = next.turnEnabled;
      sb.turnKeyIdMasked = next.turnKeyIdMasked;
      saveSandboxState(sb);
    } else if (paths.assistantStateFile) {
      writeJsonAtomic(paths.assistantStateFile, next);
    }
    return next;
  }

  function getVerraHostBin() {
    return path.join(paths.applicationsDir, "Verra.app", "Contents", "MacOS", "verra-host");
  }

  async function isHostProcessRunning() {
    if (isSandbox) {
      return Boolean(getSandboxState().hostRunning);
    }
    const res = await runCommand("/usr/bin/pgrep", ["-x", "verra-host"], { timeoutMs: 3000 }).catch(() => ({ code: 1 }));
    return res.code === 0;
  }

  function humanizeHostError(raw) {
    const text = String(raw || "").trim();
    const low = text.toLowerCase();
    if (!text) return L("电脑端「澄镜」没有响应，请重试", "Verra host did not respond. Please try again.");
    if (low.includes("isn't running") || low.includes("not running") || low.includes("glass setup") || low.includes("no such file or directory")) {
      return L("电脑端「澄镜」尚未启动，请先打开「澄镜」并上线后再试", "Verra is not running on this Mac yet. Launch Verra and wait for it to come online.");
    }
    if (low.includes("screen recording")) {
      return L("电脑端尚未开启「录屏与系统录音」权限", "Screen & System Audio Recording permission is not granted yet.");
    }
    if (low.includes("accessibility")) {
      return L("电脑端尚未开启「辅助功能」权限", "Accessibility permission is not granted yet.");
    }
    if (low.includes("remote") || low.includes("relay") || low.includes("not configured")) {
      return L("尚未配置或开启专属通道，请先完成上一步并上线", "Private relay is not configured or remote access is off. Complete the previous step first.");
    }
    if (activeServerLang === "zh") {
      return text
        .replace(/Glass\s+isn't\s+running[^.]*\.?/gi, "电脑端「澄镜」尚未启动。")
        .replace(/glass\s+setup/gi, "澄镜安装助手")
        .replace(/\bGlass\b/g, "澄镜")
        .replace(/\bglass\b/g, "澄镜");
    }
    return text
      .replace(/Glass\s+isn't\s+running[^.]*\.?/gi, "Verra host is not running.")
      .replace(/glass\s+setup/gi, "Verra Setup Assistant")
      .replace(/\bGlass\b/g, "Verra")
      .replace(/\bglass\b/g, "Verra");
  }

  async function detectXcodeInstalled() {
    if (isSandbox) return true;
    try {
      const { stdout } = await execFileAsync("xcode-select", ["-p"], { timeout: 3000 });
      return stdout.includes("Xcode.app");
    } catch {
      return false;
    }
  }

  async function getState() {
    const dmgPath = findFirstMatch(distDir, "Verra-", ".dmg");
    const ipaPath = findFirstMatch(distDir, "VerraPad-", "-unsigned.ipa");
    const altStorePath = path.join(distDir, "altstore-source.json");
    const altStoreJson = readJsonSafe(altStorePath);

    if (isSandbox) {
      const sb = getSandboxState();
      return {
        mode: "sandbox",
        sandboxDir,
        system: {
          platform: process.platform,
          arch: process.arch,
          nodeVersion: process.version,
          xcodeInstalled: true,
        },
        assets: {
          dmgPath: dmgPath ? path.basename(dmgPath) : null,
          ipaPath: ipaPath ? path.basename(ipaPath) : null,
          ipaSizeBytes: ipaPath ? fs.statSync(ipaPath).size : 0,
          altStoreAvailable: Boolean(altStoreJson),
          altStoreSource: altStoreJson,
          relayBundled: fs.existsSync(path.join(relayDir, "src", "worker.js")),
        },
        mac: {
          installed: sb.macInstalled,
          running: sb.hostRunning,
          autostart: sb.autostart,
          permissions: sb.permissions,
        },
        relay: {
          url: sb.relayUrl,
          healthy: sb.relayHealthy,
          workerName: sb.workerName,
          turnEnabled: Boolean(sb.turnEnabled),
          turnKeyIdMasked: String(sb.turnKeyIdMasked || ""),
        },
        pairing: {
          active: activePairing,
          devices: sb.pairedDevices,
        },
        ipad: {
          autorenewConfigured: sb.autorenewConfigured,
          exportedIpaPath: fs.existsSync(path.join(paths.downloadsDir, path.basename(ipaPath || "VerraPad-0.18.0-unsigned.ipa")))
            ? path.join(paths.downloadsDir, path.basename(ipaPath || "VerraPad-0.18.0-unsigned.ipa"))
            : null,
        },
        task: taskState,
        lastOpenedTarget,
      };
    }

    // Real mode read-only inspection
    const verraAppPath = path.join(paths.applicationsDir, "Verra.app");
    const verraInstalled = fs.existsSync(verraAppPath);
    const hostAlive = verraInstalled ? await isHostProcessRunning() : false;
    const settings = readJsonSafe(path.join(paths.appSupportDir, "settings.json"), {});
    const status = readJsonSafe(path.join(paths.appSupportDir, "status.json"), {});
    const relayUrl = settings?.relay || status?.relay || "";
    const xcodeInstalled = await detectXcodeInstalled();

    let pairedDevices = [];
    if (verraInstalled && fs.existsSync(getVerraHostBin())) {
      try {
        const { stdout } = await execFileAsync(getVerraHostBin(), ["link", "--list", "--json"], { timeout: 5000 });
        const parsed = JSON.parse(stdout);
        pairedDevices = Array.isArray(parsed) ? parsed : (parsed.passes || []);
      } catch {}
    }

    const autorenewPlist = path.join(paths.launchAgentsDir, "com.verra.ipad.autorenew.plist");
    const meta = getAssistantMeta();

    return {
      mode: "real",
      sandboxDir: null,
      system: {
        platform: process.platform,
        arch: process.arch,
        nodeVersion: process.version,
        xcodeInstalled,
      },
      assets: {
        dmgPath: dmgPath ? path.basename(dmgPath) : null,
        ipaPath: ipaPath ? path.basename(ipaPath) : null,
        ipaSizeBytes: ipaPath ? fs.statSync(ipaPath).size : 0,
        altStoreAvailable: Boolean(altStoreJson),
        altStoreSource: altStoreJson,
        relayBundled: fs.existsSync(path.join(relayDir, "src", "worker.js")),
      },
      mac: {
        installed: verraInstalled,
        running: hostAlive && Boolean(status?.capturing || status?.remote === "ready"),
        autostart: Boolean(settings?.autostart),
        permissions: {
          screen_recording: Boolean(status?.screen_recording),
          accessibility: Boolean(status?.accessibility),
          capturing: hostAlive && Boolean(status?.capturing),
          remote: hostAlive ? (status?.remote || "off") : "off",
        },
      },
      relay: {
        url: relayUrl,
        healthy: status?.remote === "ready",
        workerName: meta.workerName,
        turnEnabled: meta.turnEnabled,
        turnKeyIdMasked: meta.turnKeyIdMasked,
      },
      pairing: {
        active: activePairing,
        devices: pairedDevices,
      },
      ipad: {
        autorenewConfigured: fs.existsSync(autorenewPlist),
        exportedIpaPath: null,
      },
      task: taskState,
      lastOpenedTarget,
    };
  }

  async function installMacApp() {
    if (isSandbox) {
      const sb = getSandboxState();
      const fakeApp = path.join(paths.applicationsDir, "Verra.app", "Contents", "MacOS");
      fs.mkdirSync(fakeApp, { recursive: true });
      fs.writeFileSync(path.join(fakeApp, "verra-host"), "#!/bin/sh\necho sandbox\n", { mode: 0o755 });
      sb.macInstalled = true;
      saveSandboxState(sb);
      appendLog(L("封闭沙盒：已模拟安装 Verra.app 并解除隔离属性", "Sandbox: simulated installing Verra.app and clearing quarantine"));
      return { ok: true, installedPath: path.join(paths.applicationsDir, "Verra.app") };
    }

    const dmgPath = findFirstMatch(distDir, "Verra-", ".dmg");
    if (!dmgPath) {
      throw new Error(L("未找到 Verra-*.dmg 安装包，请先确认发布包完整", "Verra-*.dmg not found. Please make sure the release bundle is intact."));
    }
    const mountDir = fs.mkdtempSync(path.join(os.tmpdir(), "verra-dmg-"));
    try {
      appendLog(L(`正在挂载镜像 ${path.basename(dmgPath)}...`, `Mounting ${path.basename(dmgPath)}...`));
      const attach = await runCommand("hdiutil", ["attach", "-nobrowse", "-readonly", "-mountpoint", mountDir, dmgPath], {
        onLine: appendLog,
      });
      if (attach.code !== 0) throw new Error(L("挂载 DMG 失败", "Failed to mount DMG"));

      const srcApp = path.join(mountDir, "Verra.app");
      const dstApp = path.join(paths.applicationsDir, "Verra.app");
      if (!fs.existsSync(srcApp)) throw new Error(L("DMG 内未找到 Verra.app", "Verra.app not found inside DMG"));

      appendLog(L("正在安装 Verra.app 到 /Applications...", "Installing Verra.app to /Applications..."));
      fs.rmSync(dstApp, { recursive: true, force: true });
      const copy = await runCommand("ditto", [srcApp, dstApp], { onLine: appendLog });
      if (copy.code !== 0) throw new Error(L("复制 Verra.app 失败", "Failed to copy Verra.app"));

      appendLog(L("正在解除 macOS 隔离属性 (xattr -cr)...", "Clearing macOS quarantine attributes (xattr -cr)..."));
      await runCommand("xattr", ["-cr", dstApp], { onLine: appendLog });
      return { ok: true, installedPath: dstApp };
    } finally {
      await runCommand("hdiutil", ["detach", mountDir, "-quiet"]).catch(() => {});
      fs.rmSync(mountDir, { recursive: true, force: true });
    }
  }

  async function deployCloudflare({ workerName = "verra" } = {}) {
    const cleanName = String(workerName || "verra").trim().toLowerCase();
    if (!WORKER_NAME_RE.test(cleanName)) {
      throw new Error(L("Worker 名称只能以小写字母开头，包含小写字母、数字和连字符", "Worker name must start with a lowercase letter and contain only lowercase letters, numbers, and hyphens."));
    }

    taskState = {
      running: true,
      kind: "cloudflare_deploy",
      status: "running",
      message: L("正在部署你的专属 Cloudflare 中继…", "Deploying your private Cloudflare relay…"),
      oauthUrl: null,
      logs: [],
      updatedAt: new Date().toISOString(),
    };

    try {
      if (isSandbox) {
        const sb = getSandboxState();
        appendLog(L(`封闭沙盒：检查 Worker 名称 "${cleanName}" 合法`, `Sandbox: validated Worker name "${cleanName}"`));
        appendLog(L("封闭沙盒：模拟 Cloudflare OAuth 授权通过", "Sandbox: simulated Cloudflare OAuth approval"));
        const mockUrl = `http://127.0.0.1:${serverPort}/mock-relay`;
        appendLog(L(`封闭沙盒：已部署极简中继至 ${mockUrl}`, `Sandbox: deployed mock relay to ${mockUrl}`));
        const probe = await probeRelayHealth(mockUrl);
        if (!probe.ok) {
          throw new Error(L(`回环健康检查失败：${probe.detail}`, `Loopback health check failed: ${probe.detail}`));
        }
        appendLog(L(`连通性实测通过：${probe.detail}`, `Connectivity check passed: ${probe.detail}`));
        sb.workerName = cleanName;
        sb.relayUrl = mockUrl;
        sb.relayHealthy = true;
        saveSandboxState(sb);
        writeJsonAtomic(path.join(paths.appSupportDir, "settings.json"), { relay: mockUrl });
        taskState.running = false;
        taskState.status = "success";
        taskState.message = L(`专属中继部署成功：${mockUrl}`, `Private relay deployed: ${mockUrl}`);
        return { ok: true, relayUrl: mockUrl, probe };
      }

      // Real mode: prepare static assets in relay/dist/app, ensure wrangler, login if needed, deploy.
      const distApp = path.join(relayDir, "dist", "app");
      if (fs.existsSync(webDir)) {
        fs.rmSync(distApp, { recursive: true, force: true });
        fs.mkdirSync(path.dirname(distApp), { recursive: true });
        fs.cpSync(webDir, distApp, { recursive: true });
        const notices = path.join(rootDir, "THIRD_PARTY_NOTICES.md");
        if (fs.existsSync(notices)) {
          fs.copyFileSync(notices, path.join(distApp, "THIRD_PARTY_NOTICES.md"));
        }
      }

      const wranglerBin = path.join(relayDir, "node_modules", ".bin", "wrangler");
      if (!fs.existsSync(wranglerBin)) {
        appendLog(L("首次部署：正在安装轻量 wrangler 部署器…", "First-time setup: installing Wrangler CLI…"));
        const npmRes = await runCommand("npm", ["ci", "--no-audit", "--no-fund"], {
          cwd: relayDir,
          onLine: appendLog,
          timeoutMs: 240000,
        });
        if (npmRes.code !== 0) {
          throw new Error(L("安装 wrangler 失败，请检查网络连接", "Failed to install Wrangler. Please check your network connection."));
        }
      }

      appendLog(L("正在检查 Cloudflare 登录状态…", "Checking Cloudflare authentication…"));
      const who = await runCommand(wranglerBin, ["whoami"], { cwd: relayDir, timeoutMs: 30000 });
      if (who.code !== 0 || /not authenticated/i.test(who.stdout + who.stderr)) {
        appendLog(L("正在拉起浏览器进行 Cloudflare 官方 OAuth 登录，请在浏览器点蓝色 Allow…", "Opening Cloudflare OAuth in your browser—please click the blue Allow button…"));
        const login = await runCommand(wranglerBin, ["login"], {
          cwd: relayDir,
          onLine: appendLog,
          timeoutMs: 300000,
        });
        if (login.code !== 0) {
          throw new Error(L("Cloudflare 登录未完成，请重试", "Cloudflare login did not complete. Please try again."));
        }
      } else {
        appendLog(L("检测到 Cloudflare 已登录，直接开始部署…", "Cloudflare session detected; starting deployment…"));
      }

      appendLog(L(`正在向你的 Cloudflare 账号部署 Worker (${cleanName})…`, `Deploying Worker (${cleanName}) to your Cloudflare account…`));
      const dep = await runCommand(wranglerBin, ["deploy", "--name", cleanName], {
        cwd: relayDir,
        onLine: appendLog,
        timeoutMs: 180000,
      });
      const combined = dep.stdout + "\n" + dep.stderr;
      if (dep.code !== 0) {
        if (/subdomain/i.test(combined)) {
          throw new Error(L("请先在 Cloudflare 控制台 → Workers & Pages 认领一次免费 workers.dev 子域名，再点一次部署", "Please claim your free workers.dev subdomain once under Cloudflare Dashboard -> Workers & Pages, then deploy again."));
        }
        throw new Error(L("wrangler deploy 失败，请展开下方日志查看详情", "wrangler deploy failed. Open detailed logs below for details."));
      }

      const urlMatch = combined.match(/https:\/\/[a-z0-9-]+\.[a-z0-9-]+\.workers\.dev/i);
      if (!urlMatch) {
        throw new Error(L("部署已完成但未自动解析出 workers.dev 地址，请展开日志复制后填入下方自定义域名框", "Deployed, but could not parse the workers.dev URL automatically. Copy it from the logs into Custom Domain below."));
      }
      const deployedUrl = normalizeRelayUrl(urlMatch[0]);
      appendLog(L(`部署成功：${deployedUrl}`, `Deployed successfully: ${deployedUrl}`));

      const probe = await probeRelayHealth(deployedUrl);
      appendLog(L(`连通性检查：${probe.detail}`, `Health check: ${probe.detail}`));

      if (fs.existsSync(getVerraHostBin())) {
        await runCommand(getVerraHostBin(), ["config", "relay", deployedUrl], { onLine: appendLog });
        appendLog(L("已自动写入 Mac 端 Verra 中继配置", "Saved relay URL to Verra host configuration"));
      }
      saveAssistantMeta({ workerName: cleanName });

      taskState.running = false;
      taskState.status = "success";
      taskState.message = L(`已部署并配置中继：${deployedUrl}`, `Relay deployed and configured: ${deployedUrl}`);
      return { ok: true, relayUrl: deployedUrl, probe };
    } catch (err) {
      taskState.running = false;
      taskState.status = "error";
      taskState.message = String(err?.message || err);
      appendLog(L(`错误：${taskState.message}`, `Error: ${taskState.message}`));
      throw err;
    }
  }

  async function saveCustomDomain({ url }) {
    const clean = normalizeRelayUrl(url, isSandbox);
    const probe = await probeRelayHealth(clean);
    if (!probe.ok) {
      throw new Error(L(`无法访问 ${probe.url}：${probe.detail}`, `Cannot reach ${probe.url}: ${probe.detail}`));
    }
    if (isSandbox) {
      const sb = getSandboxState();
      sb.relayUrl = clean;
      sb.relayHealthy = true;
      saveSandboxState(sb);
      writeJsonAtomic(path.join(paths.appSupportDir, "settings.json"), { relay: clean });
      return { ok: true, relayUrl: clean, probe };
    }
    if (fs.existsSync(getVerraHostBin())) {
      await runCommand(getVerraHostBin(), ["config", "relay", clean]);
    }
    return { ok: true, relayUrl: clean, probe };
  }

  async function getTurnStatus() {
    const meta = getAssistantMeta();
    return {
      ok: true,
      workerName: meta.workerName,
      turnEnabled: meta.turnEnabled,
      turnKeyIdMasked: meta.turnKeyIdMasked,
    };
  }

  async function ensureWranglerReadyForTurn() {
    const wranglerBin = path.join(relayDir, "node_modules", ".bin", "wrangler");
    if (!fs.existsSync(wranglerBin)) {
      appendLog(L("正在安装轻量 wrangler 部署器…", "Installing Wrangler CLI…"));
      const npmRes = await runCommand("npm", ["ci", "--no-audit", "--no-fund"], {
        cwd: relayDir,
        onLine: appendLog,
        timeoutMs: 240000,
      });
      if (npmRes.code !== 0) {
        throw new Error(L("安装 wrangler 失败，请检查网络连接", "Failed to install Wrangler. Please check your network connection."));
      }
    }
    const who = await runCommand(wranglerBin, ["whoami"], { cwd: relayDir, timeoutMs: 30000 });
    if (who.code !== 0 || /not authenticated/i.test(who.stdout + who.stderr)) {
      throw new Error(L(
        "尚未登录 Cloudflare，请先点击上方「去 Cloudflare 登录并建好」完成授权",
        "Not signed in to Cloudflare yet. Please complete Cloudflare deployment above first."
      ));
    }
    return wranglerBin;
  }

  async function configureCloudflareTurn({ workerName, turnKeyId, turnApiToken, action } = {}) {
    const act = String(action || "").trim().toLowerCase();
    if (act !== "save" && act !== "clear") {
      throw new Error(L("不支持的 TURN 操作类型，仅支持 save 或 clear", "Unsupported TURN action. Expected \"save\" or \"clear\"."));
    }

    const currentMeta = getAssistantMeta();
    const cleanWorker = String(workerName || currentMeta.workerName || "verra").trim().toLowerCase();
    if (!WORKER_NAME_RE.test(cleanWorker)) {
      throw new Error(L(
        "Worker 名称只能以小写字母开头，包含小写字母、数字和连字符",
        "Worker name must start with a lowercase letter and contain only lowercase letters, numbers, and hyphens."
      ));
    }

    if (act === "clear") {
      if (isSandbox) {
        saveAssistantMeta({ workerName: cleanWorker, turnEnabled: false, turnKeyIdMasked: "" });
        appendLog(L(`封闭沙盒：已移除 Worker (${cleanWorker}) 的 TURN Secret 配置`, `Sandbox: cleared TURN secrets on Worker (${cleanWorker})`));
        return {
          ok: true,
          action: "clear",
          workerName: cleanWorker,
          turnEnabled: false,
          turnKeyIdMasked: "",
          message: L("已关闭并清除 TURN 外网增强配置", "Disabled and cleared TURN relay boost."),
        };
      }

      const wranglerBin = await ensureWranglerReadyForTurn();
      for (const secretName of ["TURN_KEY_ID", "TURN_KEY_API_TOKEN"]) {
        const del = await runCommand(
          wranglerBin,
          ["secret", "delete", secretName, "--name", cleanWorker, "--force"],
          { cwd: relayDir, timeoutMs: 60000 }
        );
        const out = `${del.stdout}\n${del.stderr}`;
        if (del.code !== 0 && !/not found|does not exist|no secret/i.test(out)) {
          throw new Error(L(
            `清除 Cloudflare Secret (${secretName}) 失败，请确认 Worker「${cleanWorker}」已部署`,
            `Failed to delete Cloudflare secret (${secretName}). Confirm Worker "${cleanWorker}" is deployed.`
          ));
        }
      }
      saveAssistantMeta({ workerName: cleanWorker, turnEnabled: false, turnKeyIdMasked: "" });
      appendLog(L(`已从 Worker (${cleanWorker}) 清除 TURN 外网增强配置`, `Cleared TURN secrets from Worker (${cleanWorker})`));
      return {
        ok: true,
        action: "clear",
        workerName: cleanWorker,
        turnEnabled: false,
        turnKeyIdMasked: "",
        message: L("已关闭并清除 TURN 外网增强配置", "Disabled and cleared TURN relay boost."),
      };
    }

    // action === "save"
    const cleanKeyId = String(turnKeyId || "").trim();
    const cleanToken = String(turnApiToken || "").trim();
    if (!TURN_KEY_ID_RE.test(cleanKeyId)) {
      throw new Error(L(
        "请输入有效的 TURN Key ID（仅含字母、数字、连字符或下划线）",
        "Please enter a valid TURN Key ID (letters, numbers, hyphens, or underscores)."
      ));
    }
    if (cleanToken.length < 8) {
      throw new Error(L(
        "请输入完整的 TURN API Token",
        "Please enter the full TURN API Token."
      ));
    }

    const masked = maskTurnKeyId(cleanKeyId);

    if (isSandbox) {
      if (cleanToken === "SANDBOX_INVALID_401") {
        throw new Error(L(
          "TURN 凭证无效（HTTP 401），请检查 TURN Key ID 与 API Token 是否填写正确",
          "Invalid TURN credentials (HTTP 401). Please double-check your TURN Key ID and API Token."
        ));
      }
      if (cleanToken === "SANDBOX_TIMEOUT") {
        throw new Error(L(
          "验证 Cloudflare TURN 凭证超时，请检查网络连接（国内请确认代理/VPN 已开启）",
          "Timed out verifying Cloudflare TURN credentials. Check your network (enable VPN/proxy in Mainland China)."
        ));
      }
      saveAssistantMeta({ workerName: cleanWorker, turnEnabled: true, turnKeyIdMasked: masked });
      appendLog(L(
        `封闭沙盒：TURN 凭证验活通过（Key ID: ${masked}），已模拟写入 Worker (${cleanWorker})`,
        `Sandbox: TURN credentials verified (Key ID: ${masked}) and written to Worker (${cleanWorker})`
      ));
      return {
        ok: true,
        action: "save",
        workerName: cleanWorker,
        turnEnabled: true,
        turnKeyIdMasked: masked,
        message: L("验证通过！免费 TURN 外网增强已开启", "Verified! Free TURN relay boost is now enabled."),
      };
    }

    await verifyCloudflareTurnCredentials(cleanKeyId, cleanToken);
    const wranglerBin = await ensureWranglerReadyForTurn();

    const putId = await runCommand(
      wranglerBin,
      ["secret", "put", "TURN_KEY_ID", "--name", cleanWorker],
      { cwd: relayDir, stdinText: cleanKeyId, timeoutMs: 60000 }
    );
    if (putId.code !== 0) {
      throw new Error(L(
        `写入 TURN_KEY_ID 失败，请确认 Worker「${cleanWorker}」已在上方部署成功`,
        `Failed to write TURN_KEY_ID secret. Confirm Worker "${cleanWorker}" has been deployed above.`
      ));
    }

    const putToken = await runCommand(
      wranglerBin,
      ["secret", "put", "TURN_KEY_API_TOKEN", "--name", cleanWorker],
      { cwd: relayDir, stdinText: cleanToken, timeoutMs: 60000 }
    );
    if (putToken.code !== 0) {
      throw new Error(L(
        `写入 TURN_KEY_API_TOKEN 失败，请确认 Worker「${cleanWorker}」已在上方部署成功`,
        `Failed to write TURN_KEY_API_TOKEN secret. Confirm Worker "${cleanWorker}" has been deployed above.`
      ));
    }

    saveAssistantMeta({ workerName: cleanWorker, turnEnabled: true, turnKeyIdMasked: masked });
    appendLog(L(
      `TURN 凭证验活通过（Key ID: ${masked}），已安全写入 Worker (${cleanWorker})`,
      `TURN credentials verified (Key ID: ${masked}) and saved to Worker (${cleanWorker})`
    ));
    return {
      ok: true,
      action: "save",
      workerName: cleanWorker,
      turnEnabled: true,
      turnKeyIdMasked: masked,
      message: L("验证通过！免费 TURN 外网增强已开启", "Verified! Free TURN relay boost is now enabled."),
    };
  }

  async function startHost({ autostart = false } = {}) {
    if (isSandbox) {
      const sb = getSandboxState();
      sb.hostRunning = true;
      sb.autostart = Boolean(autostart);
      if (sb.permissions.screen_recording && sb.permissions.accessibility) {
        sb.permissions.capturing = true;
        sb.permissions.remote = sb.relayUrl ? "ready" : "off";
      }
      saveSandboxState(sb);
      return { ok: true, permissions: sb.permissions };
    }

    const appPath = path.join(paths.applicationsDir, "Verra.app");
    if (!fs.existsSync(appPath)) {
      throw new Error(L("尚未安装 /Applications/Verra.app", "/Applications/Verra.app is not installed yet."));
    }
    await runCommand("open", [appPath]);
    // Wait up to 4s for verra-host process & status file to initialize
    for (let i = 0; i < 16; i += 1) {
      if (await isHostProcessRunning()) break;
      await new Promise((r) => setTimeout(r, 250));
    }
    await new Promise((r) => setTimeout(r, 400));
    if (fs.existsSync(getVerraHostBin())) {
      await runCommand(getVerraHostBin(), ["remote", "on"]).catch(() => {});
      if (autostart) {
        await runCommand(getVerraHostBin(), ["config", "autostart", "on"]).catch(() => {});
      }
    }
    return { ok: true };
  }

  async function createPairingLink() {
    if (isSandbox) {
      const sb = getSandboxState();
      if (!sb.relayUrl) {
        throw new Error(L("请先完成第 1 步部署中继后再生成配对二维码", "Please deploy your relay in Step 1 before creating a pairing QR code."));
      }
      const code = crypto.randomBytes(16).toString("hex");
      const url = `${sb.relayUrl}/app/?r=${sb.hostPublicKey}#l=${code}`;
      const qrSvg = renderQrSvg(url);
      activePairing = {
        url,
        qrSvg,
        createdAt: new Date().toISOString(),
        expiresIn: L("24 小时（一次性兑换）", "24 hours (one-time redeem)"),
      };
      return activePairing;
    }

    const bin = getVerraHostBin();
    const appPath = path.join(paths.applicationsDir, "Verra.app");
    if (!fs.existsSync(bin)) {
      throw new Error(L("未找到电脑端「澄镜」，请先回到上一步完成安装", "Verra.app not found. Please return to the previous step to install it."));
    }

    // If Verra.app is installed but not currently running, launch it automatically before creating a pairing code.
    if (!(await isHostProcessRunning()) && fs.existsSync(appPath)) {
      await runCommand("open", [appPath]).catch(() => {});
      for (let i = 0; i < 20; i += 1) {
        await new Promise((r) => setTimeout(r, 250));
        if (await isHostProcessRunning()) {
          await new Promise((r) => setTimeout(r, 600));
          break;
        }
      }
    }

    let res = await runCommand(bin, ["link", "--anywhere", "--owner", "--for", "24h", "--json"], { timeoutMs: 15000 });
    if (res.code !== 0) {
      // One more short retry in case status.json just finished writing after launch
      await new Promise((r) => setTimeout(r, 900));
      res = await runCommand(bin, ["link", "--anywhere", "--owner", "--for", "24h", "--json"], { timeoutMs: 15000 });
    }
    if (res.code !== 0) {
      throw new Error(L(`生成配对码失败：${humanizeHostError(res.stderr || res.stdout)}`, `Failed to create pairing code: ${humanizeHostError(res.stderr || res.stdout)}`));
    }
    const data = JSON.parse(res.stdout);
    const url = data.url || data.link;
    if (!url) throw new Error(L("主机未返回有效配对链接", "Host did not return a valid pairing link."));
    activePairing = {
      url,
      qrSvg: renderQrSvg(url),
      createdAt: new Date().toISOString(),
      expiresIn: L("24 小时（一次性兑换，兑换后自动续期）", "24 hours (one-time redeem, auto-renewed after pairing)"),
    };
    return activePairing;
  }

  async function revokeDevice({ id }) {
    const cleanId = String(id || "").trim();
    if (!cleanId) throw new Error(L("缺少设备 ID", "Missing device ID"));
    if (isSandbox) {
      const sb = getSandboxState();
      sb.pairedDevices = sb.pairedDevices.filter((d) => d.id !== cleanId);
      saveSandboxState(sb);
      return { ok: true };
    }
    const res = await runCommand(getVerraHostBin(), ["link", "--revoke", cleanId], { timeoutMs: 10000 });
    if (res.code !== 0) throw new Error(L(`移除设备失败：${humanizeHostError(res.stderr || res.stdout)}`, `Failed to remove device: ${humanizeHostError(res.stderr || res.stdout)}`));
    return { ok: true };
  }

  async function revealUnsignedIpa() {
    const ipaPath = findFirstMatch(distDir, "VerraPad-", "-unsigned.ipa");
    if (!ipaPath) {
      throw new Error(L("当前发行包未包含 VerraPad-unsigned.ipa，请先运行 build-unsigned-ipa.zsh 生成", "VerraPad-unsigned.ipa not found in this bundle."));
    }
    const target = path.join(paths.downloadsDir, path.basename(ipaPath));
    fs.mkdirSync(paths.downloadsDir, { recursive: true });
    fs.copyFileSync(ipaPath, target);
    if (!isSandbox) {
      await runCommand("open", ["-R", target]).catch(() => {});
    }
    return { ok: true, exportedPath: target, sizeBytes: fs.statSync(target).size };
  }

  async function inspectXcode() {
    if (isSandbox) {
      const sb = getSandboxState();
      const simName = L("模拟 iPad Air", "Demo iPad Air");
      return {
        xcodeInstalled: true,
        accountSignedIn: true,
        teams: [{ id: "DEMO000001", name: L("Personal Team (演示)", "Personal Team (Demo)"), is_free: true }],
        ipads: [
          {
            name: simName,
            model: "iPad Air",
            udid: "00000000-DEMO",
            coredevice_id: "DEMO-ID",
            pairing_state: "paired",
            state: "connected",
            transport: "wired",
            reachable: true,
          },
        ],
        reachableIpads: [
          { name: simName, model: "iPad Air", state: "connected", transport: "wired", reachable: true },
        ],
        deviceError: "",
        autorenewConfigured: Boolean(sb.autorenewConfigured),
        configuredDeviceName: sb.autorenewConfigured ? simName : "",
        nextExpiry: sb.autorenewConfigured ? L("7 天后自动续期", "Auto-renews in 7 days") : "",
      };
    }

    const script = path.join(iosDir, "scripts", "renew-ipad.py");
    if (!fs.existsSync(script)) {
      return {
        xcodeInstalled: await detectXcodeInstalled(),
        accountSignedIn: false,
        teams: [],
        ipads: [],
        reachableIpads: [],
        deviceError: L("未找到 ios/scripts/renew-ipad.py", "ios/scripts/renew-ipad.py not found"),
        autorenewConfigured: fs.existsSync(path.join(paths.launchAgentsDir, "com.verra.ipad.autorenew.plist")),
        configuredDeviceName: "",
        nextExpiry: "",
      };
    }

    const res = await runCommand("/usr/bin/python3", [script, "inspect", "--json"], { timeoutMs: 18000 });
    if (res.code !== 0) {
      throw new Error((res.stderr || res.stdout).trim() || L("检测 Xcode 环境失败", "Failed to inspect Xcode environment"));
    }
    return JSON.parse(res.stdout.trim());
  }

  async function runXcodeFullInstall({ teamId = "", device = "" } = {}) {
    if (taskState.running) {
      throw new Error(L("已有后台任务正在运行，请等待当前步骤完成", "Another background task is already running. Please wait for it to finish."));
    }
    resetTask("xcode_install", L("正在检查 Xcode、Apple ID 与已连接的 iPad…", "Checking Xcode, Apple ID, and connected iPad…"));

    const job = (async () => {
      try {
        if (isSandbox) {
          const steps = activeServerLang === "zh" ? [
            "[1/5] 已检测到 Xcode 与免费 Apple ID 个人团队",
            "[2/5] 已发现已连接的「模拟 iPad Air」（有线）",
            "[3/5] 已导入干净的 VerraPad 工程并分配专属签名包名",
            "[4/5] 签名编译并静默推送安装到模拟 iPad 成功",
            "[5/5] 已开启后台每 3.5 天纯 Wi-Fi 自动续期服务",
          ] : [
            "[1/5] Detected Xcode and free Apple ID Personal Team",
            "[2/5] Found connected Demo iPad Air (USB)",
            "[3/5] Imported clean VerraPad project with unique bundle ID",
            "[4/5] Signed, built, and installed VerraPad to Demo iPad",
            "[5/5] Enabled automatic Wi-Fi renewal every 3.5 days",
          ];
          for (const line of steps) {
            appendLog(line);
            taskState.message = line.replace(/^\[[0-9/]+\]\s*/, "");
            await new Promise((r) => setTimeout(r, 220));
          }
          const sb = getSandboxState();
          const plist = path.join(paths.launchAgentsDir, "com.verra.ipad.autorenew.plist");
          fs.writeFileSync(plist, "<!-- sandbox mock LaunchAgent plist -->\n", "utf8");
          sb.autorenewConfigured = true;
          saveSandboxState(sb);
          taskState.running = false;
          taskState.status = "success";
          taskState.message = L("已完成导入、签装并开启每 3.5 天无线自动续期！", "Installed to iPad with automatic Wi-Fi renewal every 3.5 days!");
          return;
        }

        const script = path.join(iosDir, "scripts", "renew-ipad.py");
        if (!fs.existsSync(script)) {
          throw new Error(L("发行包中缺少 ios/scripts/renew-ipad.py，请重新下载完整发行包", "ios/scripts/renew-ipad.py is missing from this bundle."));
        }
        const args = [script, "install", "--source", iosDir];
        if (teamId) args.push("--team-id", String(teamId).trim());
        if (device) args.push("--device", String(device).trim());

        const res = await runCommand("/usr/bin/python3", args, {
          timeoutMs: 660000,
          onLine: (line) => {
            appendLog(line);
            const clean = line.replace(/^>>>\s*/, "").trim();
            if (clean.startsWith("[") || clean.startsWith("正在") || clean.startsWith("全部完成")) {
              taskState.message = clean;
            }
          },
        });
        if (res.code !== 0) {
          const errLines = (res.stderr || res.stdout || "").trim().splitlines
            ? []
            : (res.stderr || res.stdout || "").trim().split(/\r?\n/).filter(Boolean);
          const msg = errLines.reverse().find((l) => l.startsWith("错误：") || l.includes("失败")) || errLines[0] || L("Xcode 一键签装失败，请点「查看日志」查看详情", "Xcode install failed. Click View Logs for details.");
          throw new Error(msg.replace(/^错误：/, ""));
        }
        taskState.running = false;
        taskState.status = "success";
        taskState.message = L("已完成签装到 iPad 并开启每 3.5 天纯 Wi-Fi 自动续期！", "Installed to iPad with automatic Wi-Fi renewal every 3.5 days!");
      } catch (err) {
        taskState.running = false;
        taskState.status = "error";
        taskState.message = err.message || L("Xcode 一键签装失败", "Xcode install failed");
        appendLog(`ERROR: ${taskState.message}`);
      }
    })();

    if (isSandbox) {
      await job;
    }
    return { ok: true, started: true, task: taskState };
  }

  async function openXcodeProject() {
    if (isSandbox) {
      return { ok: true, projectPath: path.join(sandboxDir, "VerraPad.xcodeproj") };
    }
    const script = path.join(iosDir, "scripts", "renew-ipad.py");
    if (!fs.existsSync(script)) {
      throw new Error(L("未找到 VerraPad 工程源码", "VerraPad project source not found."));
    }
    const res = await runCommand("/usr/bin/python3", [script, "prepare-project", "--source", iosDir], { timeoutMs: 20000 });
    if (res.code !== 0) {
      throw new Error((res.stderr || res.stdout).trim() || L("准备 Xcode 工程失败", "Failed to prepare Xcode project"));
    }
    const parsed = JSON.parse(res.stdout.trim());
    await runCommand("open", [parsed.projectPath]).catch(() => {});
    return { ok: true, ...parsed };
  }

  async function setupXcodeAutoRenew() {
    if (isSandbox) {
      const sb = getSandboxState();
      const plist = path.join(paths.launchAgentsDir, "com.verra.ipad.autorenew.plist");
      fs.writeFileSync(plist, "<!-- sandbox mock LaunchAgent plist -->\n", "utf8");
      sb.autorenewConfigured = true;
      saveSandboxState(sb);
      return { ok: true, plist };
    }
    const script = path.join(iosDir, "scripts", "verra-ipad-renew.zsh");
    if (!fs.existsSync(script)) {
      throw new Error(L("未找到自动续签脚本 verra-ipad-renew.zsh", "Auto-renew script verra-ipad-renew.zsh not found."));
    }
    const res = await runCommand(script, ["setup"], { timeoutMs: 60000, onLine: appendLog });
    if (res.code !== 0) {
      throw new Error((res.stderr || res.stdout).trim() || L("安装自动续签失败，请先用数据线连接 iPad 并在 Xcode 配对一次", "Failed to enable auto-renew. Connect your iPad via USB and pair in Xcode once."));
    }
    return { ok: true, output: res.stdout.trim() };
  }

  async function openTarget({ target }) {
    const uri = SETTINGS_TARGETS[target];
    if (!uri) throw new Error(L(`不支持的跳转目标: ${target}`, `Unsupported target: ${target}`));
    lastOpenedTarget = { target, uri, at: new Date().toISOString() };
    if (!isSandbox) {
      if (uri.startsWith("app:")) {
        await runCommand("open", ["-a", uri.slice(4)]).catch(() => {});
      } else {
        await runCommand("open", [uri]).catch(() => {});
      }
    }
    return { ok: true, uri };
  }

  async function cleanupTempCache() {
    if (fs.existsSync(paths.tempCacheDir)) {
      fs.rmSync(paths.tempCacheDir, { recursive: true, force: true });
    }
    return { ok: true, cleaned: paths.tempCacheDir };
  }

  async function sandboxSimulate({ action }) {
    if (!isSandbox) throw new Error(L("仅在 --sandbox 封闭测试模式下可用", "Available only in --sandbox demo mode"));
    const sb = getSandboxState();
    if (action === "grant_screen") {
      sb.permissions.screen_recording = true;
    } else if (action === "grant_accessibility") {
      sb.permissions.accessibility = true;
    } else if (action === "grant_all") {
      sb.permissions.screen_recording = true;
      sb.permissions.accessibility = true;
      sb.hostRunning = true;
      sb.permissions.capturing = true;
      sb.permissions.remote = sb.relayUrl ? "ready" : "off";
    } else if (action === "simulate_ipad_connect") {
      const id = "sim" + crypto.randomBytes(3).toString("hex");
      sb.pairedDevices.push({
        id,
        label: L("模拟 iPad Air (沙盒验证)", "Demo iPad Air (Sandbox)"),
        owner: true,
        createdAt: new Date().toISOString(),
      });
    } else if (action === "reset") {
      activePairing = null;
      lastOpenedTarget = null;
      taskState = { running: false, kind: null, status: "idle", message: "", oauthUrl: null, logs: [], updatedAt: null };
      saveSandboxState(defaultSandboxState());
      return { ok: true };
    } else {
      throw new Error(L(`未知模拟动作: ${action}`, `Unknown simulation action: ${action}`));
    }
    if (sb.permissions.screen_recording && sb.permissions.accessibility && sb.hostRunning) {
      sb.permissions.capturing = true;
      sb.permissions.remote = sb.relayUrl ? "ready" : "off";
    }
    saveSandboxState(sb);
    return { ok: true, state: sb };
  }

  return {
    isSandbox,
    setPort(p) { serverPort = p; },
    getState,
    installMacApp,
    deployCloudflare,
    saveCustomDomain,
    getTurnStatus,
    configureCloudflareTurn,
    startHost,
    createPairingLink,
    revokeDevice,
    revealUnsignedIpa,
    inspectXcode,
    runXcodeFullInstall,
    openXcodeProject,
    setupXcodeAutoRenew,
    openTarget,
    cleanupTempCache,
    sandboxSimulate,
  };
}

function readBodyJson(req) {
  return new Promise((resolve, reject) => {
    let raw = "";
    req.on("data", (chunk) => {
      raw += chunk;
      if (raw.length > 1024 * 64) {
        reject(new Error("请求体过大"));
      }
    });
    req.on("end", () => {
      if (!raw.trim()) return resolve({});
      try {
        resolve(JSON.parse(raw));
      } catch {
        reject(new Error("JSON 格式错误"));
      }
    });
    req.on("error", reject);
  });
}

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
  });
  res.end(body);
}

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".json": "application/json; charset=utf-8",
};

export function startAssistantServer(opts = {}) {
  const token = crypto.randomBytes(16).toString("hex");
  const ctx = createAssistantContext(opts);

  const server = http.createServer(async (req, res) => {
    const parsed = new URL(req.url || "/", "http://127.0.0.1");
    const pathname = parsed.pathname;

    // Built-in loopback mock relay endpoint (only in --sandbox mode)
    if (ctx.isSandbox && (pathname === "/mock-relay/app" || pathname === "/mock-relay/app/")) {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" });
      res.end("<!doctype html><html><head><title>澄镜 Verra (沙盒模拟中继)</title><link rel=\"manifest\" href=\"manifest.webmanifest\"></head><body>Mock Verra Relay OK</body></html>");
      return;
    }

    // Serve static frontend files
    if (req.method === "GET" && !pathname.startsWith("/api/")) {
      const rel = pathname === "/" ? "index.html" : pathname.replace(/^\/+/, "");
      const filePath = path.resolve(PUBLIC_DIR, rel);
      if (!filePath.startsWith(PUBLIC_DIR) || !fs.existsSync(filePath) || fs.statSync(filePath).isDirectory()) {
        res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
        res.end("Not Found");
        return;
      }
      const ext = path.extname(filePath);
      if (rel === "index.html") {
        const html = fs.readFileSync(filePath, "utf8").replace("__VERRA_CSRF_TOKEN__", token);
        res.writeHead(200, { "Content-Type": MIME_TYPES[".html"], "Cache-Control": "no-store" });
        res.end(html);
        return;
      }
      res.writeHead(200, { "Content-Type": MIME_TYPES[ext] || "application/octet-stream", "Cache-Control": "no-store" });
      fs.createReadStream(filePath).pipe(res);
      return;
    }

    // API routes
    const reqLangHeader = String(req.headers["x-verra-lang"] || "").toLowerCase();
    if (reqLangHeader.startsWith("zh")) activeServerLang = "zh";
    else if (reqLangHeader.startsWith("en")) activeServerLang = "en";

    try {
      if (req.method === "GET" && pathname === "/api/state") {
        return sendJson(res, 200, await ctx.getState());
      }
      if (req.method === "GET" && pathname === "/api/cloudflare/turn") {
        return sendJson(res, 200, await ctx.getTurnStatus());
      }
      if (req.method === "GET" && pathname === "/api/ipad/xcode-status") {
        return sendJson(res, 200, await ctx.inspectXcode());
      }

      if (req.method === "POST") {
        if (req.headers["x-verra-token"] !== token) {
          return sendJson(res, 403, { error: L("无效的本地会话令牌，请刷新页面重试", "Invalid local session token. Please refresh and try again.") });
        }
        const body = await readBodyJson(req);

        switch (pathname) {
          case "/api/install-mac":
            return sendJson(res, 200, await ctx.installMacApp());
          case "/api/cloudflare/deploy":
            return sendJson(res, 200, await ctx.deployCloudflare(body));
          case "/api/cloudflare/custom-domain":
            return sendJson(res, 200, await ctx.saveCustomDomain(body));
          case "/api/cloudflare/turn":
            return sendJson(res, 200, await ctx.configureCloudflareTurn(body));
          case "/api/host/start":
            return sendJson(res, 200, await ctx.startHost(body));
          case "/api/pairing/create":
            return sendJson(res, 200, await ctx.createPairingLink());
          case "/api/pairing/revoke":
            return sendJson(res, 200, await ctx.revokeDevice(body));
          case "/api/ipad/reveal-ipa":
            return sendJson(res, 200, await ctx.revealUnsignedIpa());
          case "/api/ipad/xcode-install":
            return sendJson(res, 200, await ctx.runXcodeFullInstall(body));
          case "/api/ipad/xcode-open":
            return sendJson(res, 200, await ctx.openXcodeProject());
          case "/api/ipad/setup-autorenew":
            return sendJson(res, 200, await ctx.setupXcodeAutoRenew());
          case "/api/open-settings":
            return sendJson(res, 200, await ctx.openTarget(body));
          case "/api/cleanup-cache":
            return sendJson(res, 200, await ctx.cleanupTempCache());
          case "/api/sandbox/simulate":
            return sendJson(res, 200, await ctx.sandboxSimulate(body));
          default:
            return sendJson(res, 404, { error: L("未知接口", "Unknown endpoint") });
        }
      }

      sendJson(res, 405, { error: "Method Not Allowed" });
    } catch (err) {
      sendJson(res, 400, { error: String(err?.message || err) });
    }
  });

  return new Promise((resolve, reject) => {
    server.on("error", reject);
    server.listen(opts.port || 0, "127.0.0.1", () => {
      const addr = server.address();
      ctx.setPort(addr.port);
      const url = `http://127.0.0.1:${addr.port}`;
      resolve({ server, port: addr.port, url, token, ctx });
    });
  });
}

// CLI entrypoint
if (process.argv[1] && path.resolve(process.argv[1]) === __filename) {
  const opts = parseArgs(process.argv.slice(2));
  startAssistantServer(opts)
    .then(({ url, ctx }) => {
      const modeLabel = ctx.isSandbox ? `封闭沙盒 (${opts.sandboxDir})` : "本机正式模式";
      console.log(`VERRA_ASSISTANT_URL=${url}`);
      console.log(`澄镜 Verra 安装助手已启动：${url}  [模式：${modeLabel}]`);
      if (opts.exitOnStdinEof) {
        process.stdin.resume();
        process.stdin.on("end", () => process.exit(0));
        process.stdin.on("close", () => process.exit(0));
      }
      if (!opts.noOpen) {
        spawn("open", [url], { detached: true, stdio: "ignore" }).unref();
      }
    })
    .catch((err) => {
      console.error("启动安装助手失败：", err);
      process.exit(1);
    });
}
