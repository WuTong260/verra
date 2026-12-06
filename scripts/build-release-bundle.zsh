#!/bin/zsh
set -euo pipefail

# 将 Verra 打包为一份干净、零个人隐私的「离线一键发行包」zip
# 内含：图形化安装助手 + 285行极简Worker源码与预构建网页 + Mac端DMG + 原生未签名IPA + AltStore源 + 图文手册

REPO_ROOT="${0:A:h:h}"
DIST_DIR="${VERRA_DIST_DIR:-${REPO_ROOT}/dist}"
INFO_PLIST="${REPO_ROOT}/ios/VerraPad/App/Info.plist"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST" 2>/dev/null || echo "0.16.0")

DMG_FILE="${DIST_DIR}/Verra-${VERSION}-arm64.dmg"
IPA_FILE="${DIST_DIR}/VerraPad-${VERSION}-unsigned.ipa"
ALTSTORE_FILE="${DIST_DIR}/altstore-source.json"
OUT_ZIP="${DIST_DIR}/Verra-Release-Bundle-${VERSION}-arm64.zip"

if [[ ! -f "$DMG_FILE" ]]; then
  print -u2 "错误：未找到 Mac 端安装包 ${DMG_FILE}"
  exit 1
fi
if [[ ! -f "$IPA_FILE" ]]; then
  print -u2 "错误：未找到 iPad 未签名安装包 ${IPA_FILE}（请先运行 ios/scripts/build-unsigned-ipa.zsh）"
  exit 1
fi

STAGE_ROOT=$(mktemp -d "/tmp/verra-release-bundle.XXXXXXXX")
trap 'rm -rf "$STAGE_ROOT"' EXIT

BUNDLE="${STAGE_ROOT}/Verra-${VERSION}"
mkdir -p \
  "${BUNDLE}/assistant/public" \
  "${BUNDLE}/dist" \
  "${BUNDLE}/relay/dist/app" \
  "${BUNDLE}/docs"

# 1. Native standalone macOS Setup Assistant window + Node.js backend
ASSISTANT_APP="${DIST_DIR}/Verra Setup Assistant.app"
if [[ ! -d "$ASSISTANT_APP" ]]; then
  "${REPO_ROOT}/assistant/native/build-assistant-app.zsh"
fi
cp -R "$ASSISTANT_APP" "${BUNDLE}/Verra Setup Assistant.app"

cp "${REPO_ROOT}/assistant/server.mjs" "${BUNDLE}/assistant/"
cp "${REPO_ROOT}/assistant/qr.mjs" "${BUNDLE}/assistant/"
cp "${REPO_ROOT}/assistant/打开安装助手.command" "${BUNDLE}/assistant/"
cp -R "${REPO_ROOT}/assistant/public/." "${BUNDLE}/assistant/public/"
chmod +x "${BUNDLE}/assistant/server.mjs" "${BUNDLE}/assistant/打开安装助手.command"

# 2. Prebuilt Relay Worker + Static Web Assets (no node_modules bloat)
cp -R "${REPO_ROOT}/relay/src" "${BUNDLE}/relay/src"
cp "${REPO_ROOT}/relay/wrangler.jsonc" "${BUNDLE}/relay/"
cp "${REPO_ROOT}/relay/package.json" "${BUNDLE}/relay/"
cp "${REPO_ROOT}/relay/package-lock.json" "${BUNDLE}/relay/"
cp -R "${REPO_ROOT}/web/." "${BUNDLE}/relay/dist/app/"
cp "${REPO_ROOT}/THIRD_PARTY_NOTICES.md" "${BUNDLE}/relay/dist/app/THIRD_PARTY_NOTICES.md"

# 3. Clean iOS source tree for one-click Xcode signing & Wi-Fi auto-renew (~368 KB raw, zero personal Team ID)
if git -C "$REPO_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git -C "$REPO_ROOT" archive HEAD ios | /usr/bin/tar -xf - -C "$BUNDLE"
else
  /usr/bin/rsync -a --exclude 'xcuserdata' --exclude '.build' --exclude '.swiftpm' "${REPO_ROOT}/ios/" "${BUNDLE}/ios/"
fi
# Safety check: ensure zero personal DEVELOPMENT_TEAM leaked into bundled pbxproj
if grep -Eq "DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*[A-Z0-9]{10}" "${BUNDLE}/ios/VerraPad/VerraPad.xcodeproj/project.pbxproj"; then
  print -u2 "错误：发行包内 ios 工程意外包含个人 DEVELOPMENT_TEAM！"
  exit 1
fi

# 4. Binary deliverables
cp "$DMG_FILE" "${BUNDLE}/dist/"
cp "$IPA_FILE" "${BUNDLE}/dist/"
if [[ -f "$ALTSTORE_FILE" ]]; then
  cp "$ALTSTORE_FILE" "${BUNDLE}/dist/"
fi

# 4. Docs & Legal notices (MIT attribution intact)
cp "${REPO_ROOT}/LICENSE" "${BUNDLE}/"
cp "${REPO_ROOT}/THIRD_PARTY_NOTICES.md" "${BUNDLE}/"
if [[ -f "${REPO_ROOT}/docs/用户安装指南.md" ]]; then
  cp "${REPO_ROOT}/docs/用户安装指南.md" "${BUNDLE}/docs/"
fi
if [[ -f "${REPO_ROOT}/docs/快速开始.md" ]]; then
  cp "${REPO_ROOT}/docs/快速开始.md" "${BUNDLE}/docs/"
fi

# Remove any stray .DS_Store files before zipping
find "$BUNDLE" -name ".DS_Store" -delete

rm -f "$OUT_ZIP"
(cd "$STAGE_ROOT" && /usr/bin/zip -qry "$OUT_ZIP" "Verra-${VERSION}")

SIZE_MB=$(python3 -c "import os; print(f'{os.path.getsize(\"${OUT_ZIP}\")/1024/1024:.2f}')")
SHA256=$(/usr/bin/shasum -a 256 "$OUT_ZIP" | /usr/bin/awk '{print $1}')

print ">>> 发行包已生成：${OUT_ZIP}"
print "    大小：${SIZE_MB} MB"
print "    SHA-256：${SHA256}"
