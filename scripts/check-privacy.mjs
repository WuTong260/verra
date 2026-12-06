#!/usr/bin/env node
/**
 * Cross-platform, zero-dependency privacy & consistency guard for Verra (澄镜).
 *
 * Modes:
 *   node scripts/check-privacy.mjs                   Scan all git-tracked text files + i18n parity
 *   node scripts/check-privacy.mjs --staged          Scan only staged git index changes + i18n parity
 *   node scripts/check-privacy.mjs --exclude <path>  Exclude specific relative path(s) (repeatable)
 */

import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const DEFAULT_ROOT = path.resolve(__dirname, "..");

const SKIP_EXTENSIONS = new Set([
  ".png", ".jpg", ".jpeg", ".gif", ".webp", ".ico", ".icns", ".bmp", ".tiff",
  ".pdf", ".zip", ".dmg", ".ipa", ".tar", ".gz", ".tgz", ".xz", ".7z",
  ".woff", ".woff2", ".ttf", ".otf", ".eot",
  ".mp4", ".mov", ".m4v", ".mp3", ".wav", ".ogg",
  ".a", ".o", ".so", ".dylib", ".dll", ".exe", ".bin", ".class", ".jar",
]);

const SKIP_BASENAMES = new Set([
  "package-lock.json",
  "Cargo.lock",
  "Package.resolved",
  "yarn.lock",
  "pnpm-lock.yaml",
]);

const ALLOWED_USER_PLACEHOLDERS = new Set([
  "yourname",
  "username",
  "user",
  "you",
  "example",
  "placeholder",
]);

const ALLOWED_WORKERS_SUBDOMAINS = new Set([
  "example",
  "xxx",
  "demo",
  "test",
  "placeholder",
  "your-subdomain",
  "yourdomain",
  "account",
]);

const LEGACY_DOMAIN_ALLOWED_PREFIXES = [
  "THIRD_PARTY_NOTICES.md",
  "docs/",
  "packaging/windows/",
  "tests/e2e/",
  "scripts/check-privacy.mjs",
];

const SELF_FIXTURE_PATHS = new Set([
  "scripts/check-privacy.mjs",
  "tests/unit/privacy-check.test.mjs",
]);

function normalizeRelPath(relPath) {
  return String(relPath || "").replace(/\\/g, "/").replace(/^\.\//, "");
}

export function shouldSkipFile(relPath) {
  const norm = normalizeRelPath(relPath);
  const base = path.basename(norm);
  if (SKIP_BASENAMES.has(base)) return true;
  const ext = path.extname(base).toLowerCase();
  if (SKIP_EXTENSIONS.has(ext)) return true;
  return false;
}

function isBinaryBuffer(buf) {
  const limit = Math.min(buf.length, 8192);
  for (let i = 0; i < limit; i += 1) {
    if (buf[i] === 0) return true;
  }
  return false;
}

function isLegacyDomainAllowed(normPath) {
  return LEGACY_DOMAIN_ALLOWED_PREFIXES.some(
    (prefix) => normPath === prefix || normPath.startsWith(prefix)
  );
}

/**
 * Inspects a single text file for privacy and secret leaks.
 * Returns an array of `{ file, line, rule, message }`.
 */
export function checkFileContent(relPath, content) {
  const norm = normalizeRelPath(relPath);
  const violations = [];
  if (SELF_FIXTURE_PATHS.has(norm)) {
    return violations;
  }

  const lines = String(content || "").split(/\r?\n/);
  const isXcodeProjectFile = /\.(pbxproj|xcconfig|plist)$/i.test(norm);
  const isUnitTestFile = norm.startsWith("tests/unit/");
  const legacyAllowed = isLegacyDomainAllowed(norm);

  const localUserPathRe = /(?:^|[\s"'`(\[=,])\/Users\/([A-Za-z0-9._-]+)(?=\/|$|[\s"'`)\],;])/g;
  const workersDomainRe = /https?:\/\/([a-z0-9-]+)\.([a-z0-9-]+)\.workers\.dev\b/gi;
  const privateKeyRe = /-----BEGIN (?:RSA |EC |DSA |OPENSSH |ENCRYPTED )?PRIVATE KEY-----/;
  const turnSecretAssignRe = /\bTURN_KEY_API_TOKEN\s*[:=]\s*["']?([A-Za-z0-9_.-]{16,})["']?/;
  const bearerLiteralRe = /\bBearer\s+[A-Za-z0-9_.-]{32,}\b/;

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    const lineNo = i + 1;

    // 1. Non-empty Apple DEVELOPMENT_TEAM in Xcode project/config files
    if (isXcodeProjectFile) {
      const m = line.match(/\bDEVELOPMENT_TEAM\s*=\s*([^;\n]+)/);
      if (m) {
        const val = m[1].trim().replace(/^["']|["']$/g, "").trim();
        if (val && !val.startsWith("$(")) {
          violations.push({
            file: norm,
            line: lineNo,
            rule: "apple-team-id",
            message: `Non-empty DEVELOPMENT_TEAM ("${val}") must not be committed; use "" instead.`,
          });
        }
      }
    }

    // 2. Local macOS absolute user paths (/Users/<realname>/)
    localUserPathRe.lastIndex = 0;
    let userMatch;
    while ((userMatch = localUserPathRe.exec(line)) !== null) {
      const name = userMatch[1];
      const lower = name.toLowerCase();
      const isPlaceholder =
        ALLOWED_USER_PLACEHOLDERS.has(lower) || /^\.+$/.test(name);
      if (!isPlaceholder) {
        violations.push({
          file: norm,
          line: lineNo,
          rule: "local-user-path",
          message: `Local absolute path "/Users/${name}" detected; replace with a relative path or generic placeholder.`,
        });
      }
    }

    // 3a. Legacy upstream domain glassdesk.dev outside allowed notices/legacy fixtures
    if (!legacyAllowed && /\bglassdesk\.dev\b/i.test(line)) {
      violations.push({
        file: norm,
        line: lineNo,
        rule: "legacy-domain",
        message: 'Legacy upstream domain "glassdesk.dev" found outside allowed notice/reference files.',
      });
    }

    // 3b. Concrete personal workers.dev URLs (non-placeholder subdomains)
    workersDomainRe.lastIndex = 0;
    let workerMatch;
    while ((workerMatch = workersDomainRe.exec(line)) !== null) {
      const subdomain = workerMatch[2].toLowerCase();
      if (!ALLOWED_WORKERS_SUBDOMAINS.has(subdomain)) {
        violations.push({
          file: norm,
          line: lineNo,
          rule: "personal-worker-url",
          message: `Personal Cloudflare Worker domain "${workerMatch[0]}" detected; use a generic placeholder like "example.workers.dev".`,
        });
      }
    }

    // 3c. Local development signing certificate name
    if (/\bGlass Local Dev\b/.test(line)) {
      violations.push({
        file: norm,
        line: lineNo,
        rule: "local-cert-name",
        message: 'Local development certificate name "Glass Local Dev" must not appear in tracked files.',
      });
    }

    // 4a. Plaintext PEM private keys
    if (privateKeyRe.test(line)) {
      violations.push({
        file: norm,
        line: lineNo,
        rule: "plaintext-private-key",
        message: "Plaintext private key header detected.",
      });
    }

    // 4b. Hardcoded TURN API token or long Bearer literal (outside unit tests)
    if (!isUnitTestFile) {
      if (turnSecretAssignRe.test(line)) {
        violations.push({
          file: norm,
          line: lineNo,
          rule: "plaintext-turn-token",
          message: "Hardcoded TURN_KEY_API_TOKEN value detected.",
        });
      }
      if (bearerLiteralRe.test(line) && !line.includes("${")) {
        violations.push({
          file: norm,
          line: lineNo,
          rule: "plaintext-bearer-token",
          message: "Hardcoded Bearer token literal detected.",
        });
      }
    }
  }

  return violations;
}

/**
 * Verifies that `VERRA_I18N.zh` and `VERRA_I18N.en` in `assistant/public/i18n.js`
 * contain the exact same set of keys.
 */
export function checkI18nParity(sourceText, relPath = "assistant/public/i18n.js") {
  const norm = normalizeRelPath(relPath);
  const violations = [];
  const match = String(sourceText || "").match(/const\s+VERRA_I18N\s*=\s*(\{[\s\S]*?\n\});/);
  if (!match) {
    violations.push({
      file: norm,
      line: 1,
      rule: "i18n-parity",
      message: "Could not locate VERRA_I18N dictionary object.",
    });
    return { violations, zhCount: 0, enCount: 0 };
  }

  let dict;
  try {
    dict = vm.runInNewContext(`(${match[1]})`, Object.create(null), { timeout: 1000 });
  } catch (err) {
    violations.push({
      file: norm,
      line: 1,
      rule: "i18n-parity",
      message: `Failed to evaluate VERRA_I18N object: ${err?.message || err}`,
    });
    return { violations, zhCount: 0, enCount: 0 };
  }

  const zhKeys = Object.keys(dict?.zh || {});
  const enKeys = Object.keys(dict?.en || {});
  const zhSet = new Set(zhKeys);
  const enSet = new Set(enKeys);

  const findKeyLine = (key) => {
    const lines = String(sourceText).split(/\r?\n/);
    const re = new RegExp(`^\\s*["']?${key.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}["']?\\s*:`);
    for (let i = 0; i < lines.length; i += 1) {
      if (re.test(lines[i])) return i + 1;
    }
    return 1;
  };

  for (const k of zhKeys) {
    if (!enSet.has(k)) {
      violations.push({
        file: norm,
        line: findKeyLine(k),
        rule: "i18n-parity",
        message: `Key "${k}" exists in zh but is missing in en.`,
      });
    }
  }
  for (const k of enKeys) {
    if (!zhSet.has(k)) {
      violations.push({
        file: norm,
        line: findKeyLine(k),
        rule: "i18n-parity",
        message: `Key "${k}" exists in en but is missing in zh.`,
      });
    }
  }

  return { violations, zhCount: zhKeys.length, enCount: enKeys.length };
}

function gitRun(rootDir, args) {
  return execFileSync("git", args, { cwd: rootDir, maxBuffer: 32 * 1024 * 1024 });
}

export function runPrivacyCheck({ rootDir = DEFAULT_ROOT, staged = false, excludePaths = [] } = {}) {
  const excludeSet = new Set(excludePaths.map(normalizeRelPath));
  const violations = [];
  let scannedFiles = 0;

  let files = [];
  if (staged) {
    const raw = gitRun(rootDir, ["diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z"]).toString("utf8");
    files = raw.split("\0").filter(Boolean).map(normalizeRelPath);
  } else {
    const raw = gitRun(rootDir, ["ls-files", "-z"]).toString("utf8");
    files = raw.split("\0").filter(Boolean).map(normalizeRelPath);
  }

  let stagedI18nContent = null;
  for (const rel of files) {
    if (excludeSet.has(rel) || shouldSkipFile(rel)) continue;

    let buf;
    if (staged) {
      try {
        buf = gitRun(rootDir, ["show", `:${rel}`]);
      } catch {
        continue;
      }
    } else {
      const abs = path.join(rootDir, rel);
      if (!fs.existsSync(abs) || fs.statSync(abs).isDirectory()) continue;
      buf = fs.readFileSync(abs);
    }

    if (isBinaryBuffer(buf)) continue;
    const text = buf.toString("utf8");
    if (rel === "assistant/public/i18n.js" && staged) {
      stagedI18nContent = text;
    }

    scannedFiles += 1;
    violations.push(...checkFileContent(rel, text));
  }

  // Always check bilingual i18n parity
  const i18nRel = "assistant/public/i18n.js";
  const i18nAbs = path.join(rootDir, i18nRel);
  let i18nResult = { violations: [], zhCount: 0, enCount: 0 };
  if (stagedI18nContent !== null) {
    i18nResult = checkI18nParity(stagedI18nContent, i18nRel);
    violations.push(...i18nResult.violations);
  } else if (fs.existsSync(i18nAbs)) {
    i18nResult = checkI18nParity(fs.readFileSync(i18nAbs, "utf8"), i18nRel);
    violations.push(...i18nResult.violations);
  }

  return {
    ok: violations.length === 0,
    mode: staged ? "staged" : "all",
    scannedFiles,
    i18nCounts: { zh: i18nResult.zhCount, en: i18nResult.enCount },
    violations,
  };
}

function parseCliArgs(argv) {
  let staged = false;
  const excludePaths = [];
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--staged") {
      staged = true;
    } else if (arg === "--exclude" && argv[i + 1]) {
      excludePaths.push(argv[++i]);
    }
  }
  return { staged, excludePaths };
}

if (process.argv[1] && path.resolve(process.argv[1]) === __filename) {
  const { staged, excludePaths } = parseCliArgs(process.argv.slice(2));
  const result = runPrivacyCheck({ rootDir: DEFAULT_ROOT, staged, excludePaths });

  if (!result.ok) {
    console.error(`[check-privacy] FAILED (${result.violations.length} issue(s) found in ${result.mode} mode):`);
    for (const v of result.violations) {
      console.error(`  - ${v.file}:${v.line} [${v.rule}] ${v.message}`);
    }
    process.exit(1);
  }

  console.log(
    `[check-privacy] OK (${result.mode} mode | scanned ${result.scannedFiles} file(s) | i18n keys: zh=${result.i18nCounts.zh}, en=${result.i18nCounts.en})`
  );
}
