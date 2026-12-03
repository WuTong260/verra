#!/bin/zsh
set -euo pipefail

# 澄镜 Verra 在线一行引导脚本（适合挂在 GitHub Releases 分发）
# 用法：
#   curl -fsSL https://raw.githubusercontent.com/WuTong260/verra/main/scripts/install.zsh | zsh
# 可通过环境变量覆盖来源（便于私有镜像或本地验证）：
#   VERRA_BUNDLE_URL="https://..." VERRA_ASSISTANT_ARGS="--sandbox /tmp/demo" zsh install.zsh

VERSION="${VERRA_VERSION:-0.16.0}"
REPO="${VERRA_GITHUB_REPO:-WuTong260/verra}"
BUNDLE_NAME="Verra-Release-Bundle-${VERSION}-arm64.zip"
BUNDLE_URL="${VERRA_BUNDLE_URL:-https://github.com/${REPO}/releases/download/v${VERSION}/${BUNDLE_NAME}}"

CACHE_DIR="${VERRA_SETUP_CACHE:-${HOME}/Library/Caches/VerraSetup}"
BUNDLE_DIR="${CACHE_DIR}/bundle-${VERSION}"
TMP_ZIP="${CACHE_DIR}/${BUNDLE_NAME}.tmp"

print "=========================================="
print "  澄镜 Verra 一键安装引导器 (v${VERSION})"
print "=========================================="

if [[ "$(uname -s)" != "Darwin" ]]; then
  print -u2 "错误：当前引导器仅支持 macOS。"
  exit 1
fi

mkdir -p "$CACHE_DIR"

if [[ -n "${VERRA_LOCAL_BUNDLE:-}" && -f "${VERRA_LOCAL_BUNDLE}" ]]; then
  print ">>> 使用本地发行包：${VERRA_LOCAL_BUNDLE}"
  cp "${VERRA_LOCAL_BUNDLE}" "$TMP_ZIP"
else
  if [[ "$BUNDLE_URL" == *"<YOUR_GITHUB_USER>"* ]]; then
    print -u2 "错误：请先在 VERRA_GITHUB_REPO 或 VERRA_BUNDLE_URL 中替换为你的真实仓库下载地址。"
    exit 2
  fi
  print ">>> 正在下载发行包：${BUNDLE_URL}"
  curl -fL --progress-bar "$BUNDLE_URL" -o "$TMP_ZIP"
fi

print ">>> 正在解压并解除系统隔离属性..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR"
/usr/bin/unzip -q "$TMP_ZIP" -d "$BUNDLE_DIR"
rm -f "$TMP_ZIP"
/usr/bin/xattr -cr "$BUNDLE_DIR" 2>/dev/null || true

APP_BUNDLE=$(/usr/bin/find "$BUNDLE_DIR" -maxdepth 2 -name "澄镜安装助手.app" -type d | head -n 1)
USE_HEADLESS=0
for arg in "$@"; do
  if [[ "$arg" == "--no-open" || "$arg" == "--browser" ]]; then
    USE_HEADLESS=1
  fi
done

if [[ -n "$APP_BUNDLE" && "$USE_HEADLESS" -eq 0 ]]; then
  print ">>> 正在弹出独立图形化窗口「澄镜安装助手」..."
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
    print -u2 "错误：发行包内未找到 打开安装助手.command"
    exit 1
  fi
fi

chmod +x "$LAUNCHER"
print ">>> 启动澄镜安装助手..."
exec "$LAUNCHER" "$@"
