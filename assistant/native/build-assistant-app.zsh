#!/bin/zsh
set -euo pipefail

# 编译极轻原生窗口外壳「澄镜安装助手.app」（仅约 150 KB，AppKit + WKWebView）
# 采用匿名 ad-hoc 签名，绝不包含任何个人开发者证书或个人隐私标识。

SCRIPT_DIR="${0:A:h}"
REPO_ROOT="${SCRIPT_DIR:h:h}"
OUT_DIR="${VERRA_DIST_DIR:-${REPO_ROOT}/dist}"
APP_BUNDLE="${OUT_DIR}/澄镜安装助手.app"

WORK_DIR=$(mktemp -d "/tmp/verra-assistant-app.XXXXXXXX")
trap 'rm -rf "$WORK_DIR"' EXIT

mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

# 1. Compile native Swift WKWebView shell
MODULE_CACHE="${WORK_DIR}/module-cache"
mkdir -p "$MODULE_CACHE"
CLANG_MODULE_CACHE_PATH="$MODULE_CACHE" \
swiftc -O \
  -target arm64-apple-macosx14.0 \
  -module-cache-path "$MODULE_CACHE" \
  -framework AppKit \
  -framework WebKit \
  "${SCRIPT_DIR}/main.swift" \
  -o "${APP_BUNDLE}/Contents/MacOS/VerraSetupAssistant"

# 2. Copy Info.plist
cp "${SCRIPT_DIR}/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"

# 3. Generate AppIcon.icns from Verra macOS RGBA icon
SRC_PNG="${REPO_ROOT}/crates/verra-host/assets/icon.png"
if [[ ! -f "$SRC_PNG" ]]; then
  SRC_PNG="${REPO_ROOT}/web/icon-512.png"
fi
if [[ -f "$SRC_PNG" ]]; then
  ICONSET="${WORK_DIR}/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for sz in 16 32 128 256 512; do
    /usr/bin/sips -s format png -z $sz $sz "$SRC_PNG" --out "${ICONSET}/icon_${sz}x${sz}.png" >/dev/null
    dbl=$((sz * 2))
    /usr/bin/sips -s format png -z $dbl $dbl "$SRC_PNG" --out "${ICONSET}/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  /usr/bin/iconutil -c icns "$ICONSET" -o "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

# 4. Ad-hoc sign cleanly (required on Apple Silicon; zero personal identity)
/usr/bin/codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1

BIN_SIZE=$(/usr/bin/stat -f%z "${APP_BUNDLE}/Contents/MacOS/VerraSetupAssistant")
print ">>> 已编译独立原生窗口应用：${APP_BUNDLE}"
print "    可执行文件大小：${BIN_SIZE} bytes"
