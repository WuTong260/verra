#!/bin/zsh
set -euo pipefail

# Build the lightweight native WKWebView shell "Verra Setup Assistant.app" (~150 KB).
# Uses macOS localized bundle display names (Verra Setup Assistant / 澄镜安装助手)
# and anonymous ad-hoc signing with zero personal developer identity.

SCRIPT_DIR="${0:A:h}"
REPO_ROOT="${SCRIPT_DIR:h:h}"
OUT_DIR="${VERRA_DIST_DIR:-${REPO_ROOT}/dist}"
APP_BUNDLE="${OUT_DIR}/Verra Setup Assistant.app"

WORK_DIR=$(mktemp -d "/tmp/verra-assistant-app.XXXXXXXX")
trap 'rm -rf "$WORK_DIR"' EXIT

rm -rf "$APP_BUNDLE" "${OUT_DIR}/澄镜安装助手.app"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources/en.lproj" "${APP_BUNDLE}/Contents/Resources/zh-Hans.lproj"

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

# 2. Copy Info.plist and create en / zh-Hans display name localization
cp "${SCRIPT_DIR}/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cat > "${APP_BUNDLE}/Contents/Resources/en.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "Verra Setup Assistant";
"CFBundleName" = "Verra Setup Assistant";
STRINGS
cat > "${APP_BUNDLE}/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "澄镜安装助手";
"CFBundleName" = "澄镜安装助手";
STRINGS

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
print ">>> Built native Setup Assistant app: ${APP_BUNDLE}"
print "    Executable size: ${BIN_SIZE} bytes"
