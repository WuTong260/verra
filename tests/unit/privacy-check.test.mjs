import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
  checkFileContent,
  checkI18nParity,
  shouldSkipFile,
} from "../../scripts/check-privacy.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..", "..");

test("shouldSkipFile ignores binaries and lockfiles while scanning source code", () => {
  assert.equal(shouldSkipFile("docs/assets/social-preview.png"), true);
  assert.equal(shouldSkipFile("dist/Verra-0.17.0-arm64.dmg"), true);
  assert.equal(shouldSkipFile("Cargo.lock"), true);
  assert.equal(shouldSkipFile("relay/package-lock.json"), true);
  assert.equal(shouldSkipFile("assistant/server.mjs"), false);
  assert.equal(shouldSkipFile("ios/VerraPad/VerraPad.xcodeproj/project.pbxproj"), false);
});

test("allows clean code, empty DEVELOPMENT_TEAM, generic placeholders, and legitimate notice files", () => {
  const cleanPbx = [
    '\t\t\t\tCODE_SIGN_STYLE = Automatic;',
    '\t\t\t\tDEVELOPMENT_TEAM = "";',
    '\t\t\t\tDEVELOPMENT_TEAM = $(CUSTOM_TEAM);',
  ].join("\n");
  assert.deepEqual(
    checkFileContent("ios/VerraPad/VerraPad.xcodeproj/project.pbxproj", cleanPbx),
    []
  );

  const cleanDoc = [
    "Copy from /Users/yourname/Downloads or /Users/example/project or /Users/<you>/app.",
    "Deploy to https://verra.example.workers.dev or https://verra.xxx.workers.dev.",
    "SCIM path /scim/v2/Users/123 and /d/C_/Users/me are valid test paths.",
  ].join("\n");
  assert.deepEqual(checkFileContent("docs/guide.md", cleanDoc), []);

  // Legacy upstream domain is allowed inside THIRD_PARTY_NOTICES.md and docs/
  assert.deepEqual(
    checkFileContent("THIRD_PARTY_NOTICES.md", "Upstream project: https://glassdesk.dev"),
    []
  );
});

test("blocks non-empty Apple DEVELOPMENT_TEAM in Xcode project files", () => {
  const dirtyPbx = [
    '\t\t\t\tCODE_SIGN_STYLE = Automatic;',
    '\t\t\t\tDEVELOPMENT_TEAM = AB12CD34EF;',
  ].join("\n");
  const hits = checkFileContent("ios/VerraPad/VerraPad.xcodeproj/project.pbxproj", dirtyPbx);
  assert.equal(hits.length, 1);
  assert.equal(hits[0].rule, "apple-team-id");
  assert.equal(hits[0].line, 2);
});

test("blocks real macOS /Users/<name>/ local paths", () => {
  const dirtyScript = 'const cfg = "/Users/alice/Library/Application Support/Verra/settings.json";\n';
  const hits = checkFileContent("scripts/example.mjs", dirtyScript);
  assert.equal(hits.length, 1);
  assert.equal(hits[0].rule, "local-user-path");
  assert.equal(hits[0].line, 1);
});

test("blocks legacy glassdesk.dev outside allowed files and personal workers.dev URLs", () => {
  const legacyHits = checkFileContent("web/main.js", 'const url = "https://glassdesk.dev/app/";');
  assert.equal(legacyHits.length, 1);
  assert.equal(legacyHits[0].rule, "legacy-domain");

  const personalWorkerHits = checkFileContent("assistant/server.mjs", 'const relay = "https://verra.alice99.workers.dev";');
  assert.equal(personalWorkerHits.length, 1);
  assert.equal(personalWorkerHits[0].rule, "personal-worker-url");
});

test("blocks plaintext private keys and hardcoded TURN API tokens", () => {
  const pemHeader = ["-----BEGIN ", "EC ", "PRIVATE KEY-----"].join("");
  const keyHits = checkFileContent("relay/src/worker.js", `${pemHeader}\nMIGHAgEAMBMGByqGSM49`);
  assert.equal(keyHits.length, 1);
  assert.equal(keyHits[0].rule, "plaintext-private-key");

  const tokenAssign = 'const TURN_KEY_API_TOKEN = "cf_live_token_1234567890abcdef";';
  const tokenHits = checkFileContent("assistant/server.mjs", tokenAssign);
  assert.equal(tokenHits.length, 1);
  assert.equal(tokenHits[0].rule, "plaintext-turn-token");

  // Unit test files may hold synthetic mock token assignments without false positive
  assert.deepEqual(checkFileContent("tests/unit/sample.test.mjs", tokenAssign), []);
});

test("checkI18nParity passes on real assistant/public/i18n.js and catches missing keys", () => {
  const realSrc = fs.readFileSync(path.join(REPO_ROOT, "assistant", "public", "i18n.js"), "utf8");
  const realRes = checkI18nParity(realSrc);
  assert.deepEqual(realRes.violations, []);
  assert.ok(realRes.zhCount > 200);
  assert.equal(realRes.zhCount, realRes.enCount);

  const brokenSrc = `
(() => {
const VERRA_I18N = {
  zh: {
    hello: "你好",
    only_zh_key: "仅中文",
  },
  en: {
    hello: "Hello",
    only_en_key: "English only",
  },
};
})();
`;
  const brokenRes = checkI18nParity(brokenSrc);
  assert.equal(brokenRes.violations.length, 2);
  assert.ok(brokenRes.violations.some((v) => v.message.includes("only_zh_key")));
  assert.ok(brokenRes.violations.some((v) => v.message.includes("only_en_key")));
});
