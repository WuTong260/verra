#!/bin/zsh
set -euo pipefail

# Verra (澄镜) one-line macOS installer & Setup Assistant launcher
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/WuTong260/verra/main/scripts/install.zsh | zsh

VERSION="${VERRA_VERSION:-0.17.0}"
REPO="${VERRA_GITHUB_REPO:-WuTong260/verra}"
BUNDLE_NAME="Verra-Release-Bundle-${VERSION}-arm64.zip"
BUNDLE_URL="${VERRA_BUNDLE_URL:-https://github.com/${REPO}/releases/download/v${VERSION}/${BUNDLE_NAME}}"

CACHE_DIR="${VERRA_SETUP_CACHE:-${HOME}/Library/Caches/VerraSetup}"
BUNDLE_DIR="${CACHE_DIR}/bundle-${VERSION}"
TMP_ZIP="${CACHE_DIR}/${BUNDLE_NAME}.tmp"

IS_ZH=0
if [[ "${VERRA_LANG:-}" == zh* ]]; then
  IS_ZH=1
elif [[ "${VERRA_LANG:-}" != en* ]]; then
  _sys_lang=$(/usr/bin/defaults read -g AppleLanguages 2>/dev/null | head -n 2 | tr -d '()," \n' || true)
  if [[ "$_sys_lang" == zh* || "${LANG:-}" == zh* ]]; then
    IS_ZH=1
  fi
fi

say() {
  if (( IS_ZH )); then print "$1"; else print "$2"; fi
}

err() {
  if (( IS_ZH )); then print -u2 "$1"; else print -u2 "$2"; fi
}

print "=========================================="
say \
  "  澄镜 Verra 一键安装引导器 (v${VERSION})" \
  "  Verra Setup Installer (v${VERSION})"
print "=========================================="

if [[ "$(uname -s)" != "Darwin" ]]; then
  err "错误：当前引导器仅支持 macOS。" "Error: This installer supports macOS only."
  exit 1
fi

mkdir -p "$CACHE_DIR"

if [[ -n "${VERRA_LOCAL_BUNDLE:-}" && -f "${VERRA_LOCAL_BUNDLE}" ]]; then
  say ">>> 使用本地发行包：${VERRA_LOCAL_BUNDLE}" ">>> Using local release bundle: ${VERRA_LOCAL_BUNDLE}"
  cp "${VERRA_LOCAL_BUNDLE}" "$TMP_ZIP"
else
  if [[ "$BUNDLE_URL" == *"<YOUR_GITHUB_USER>"* ]]; then
    err "错误：请先设置正确的仓库下载地址。" "Error: Please configure a valid release download URL."
    exit 2
  fi
  say ">>> 正在下载发行包：${BUNDLE_URL}" ">>> Downloading release bundle: ${BUNDLE_URL}"
  curl -fL --progress-bar "$BUNDLE_URL" -o "$TMP_ZIP"
fi

say ">>> 正在解压并解除系统隔离属性..." ">>> Extracting bundle and clearing macOS quarantine..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR"
/usr/bin/unzip -q "$TMP_ZIP" -d "$BUNDLE_DIR"
rm -f "$TMP_ZIP"
/usr/bin/xattr -cr "$BUNDLE_DIR" 2>/dev/null || true

APP_BUNDLE=$(/usr/bin/find "$BUNDLE_DIR" -maxdepth 2 \( -name "Verra Setup Assistant.app" -o -name "澄镜安装助手.app" \) -type d | head -n 1)
USE_HEADLESS=0
for arg in "$@"; do
  if [[ "$arg" == "--no-open" || "$arg" == "--browser" ]]; then
    USE_HEADLESS=1
  fi
done

if [[ -n "$APP_BUNDLE" && "$USE_HEADLESS" -eq 0 ]]; then
  say ">>> 正在弹出独立图形化窗口「澄镜安装助手」..." ">>> Launching Verra Setup Assistant..."
  if (( $# > 0 )); then
    /usr/bin/open -n "$APP_BUNDLE" --args "$@"
  else
    /usr/bin/open -n "$APP_BUNDLE"
  fi
  exit 0
fi

LAUNCHER="${BUNDLE_DIR}/assistant/打开安装助手.command"
if [[ ! -f "$LAUNCHER" ]]; then
  SUB_LAUNCHER=$(/usr/bin/find "$BUNDLE_DIR" -maxdepth 3 -name "打开安装助手.command" | head -n 1)
  if [[ -n "$SUB_LAUNCHER" ]]; then
    LAUNCHER="$SUB_LAUNCHER"
  else
    err "错误：发行包内未找到安装助手启动脚本。" "Error: Setup Assistant launcher script not found in bundle."
    exit 1
  fi
fi

chmod +x "$LAUNCHER"
say ">>> 启动澄镜安装助手..." ">>> Starting Verra Setup Assistant..."
exec "$LAUNCHER" "$@"
