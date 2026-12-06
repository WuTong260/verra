#!/bin/zsh
set -euo pipefail

# Verra Setup Assistant launcher (auto-downloads portable Node 22 if Node 20+ is missing).

SCRIPT_DIR="${0:A:h}"
ROOT_DIR="${SCRIPT_DIR:h}"
CACHE_DIR="${VERRA_SETUP_CACHE:-${HOME}/Library/Caches/VerraSetup}"
NODE_VERSION="v22.14.0"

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

find_compatible_node() {
  local candidate
  for candidate in \
    "$(command -v node 2>/dev/null || true)" \
    "${CACHE_DIR}/node/bin/node" \
    "/opt/homebrew/bin/node" \
    "/usr/local/bin/node"
  do
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      local major
      major=$("$candidate" -p "Number(process.versions.node.split('.')[0])" 2>/dev/null || echo 0)
      if (( major >= 20 )); then
        print "$candidate"
        return 0
      fi
    fi
  done
  return 1
}

ensure_portable_node() {
  local arch="arm64"
  if [[ "$(uname -m)" != "arm64" ]]; then
    arch="x64"
  fi
  local tarball="node-${NODE_VERSION}-darwin-${arch}.tar.gz"
  local url="https://nodejs.org/dist/${NODE_VERSION}/${tarball}"
  mkdir -p "$CACHE_DIR"
  say \
    ">>> 未检测到 Node.js 20+，正在自动获取便携版 Node (${NODE_VERSION} ${arch})..." \
    ">>> Node.js 20+ not found; downloading portable Node (${NODE_VERSION} ${arch})..."
  local tmp_tgz="${CACHE_DIR}/${tarball}.tmp"
  curl -fL --progress-bar "$url" -o "$tmp_tgz"
  rm -rf "${CACHE_DIR}/node" "${CACHE_DIR}/node-extract"
  mkdir -p "${CACHE_DIR}/node-extract"
  tar -xzf "$tmp_tgz" -C "${CACHE_DIR}/node-extract"
  mv "${CACHE_DIR}/node-extract/node-${NODE_VERSION}-darwin-${arch}" "${CACHE_DIR}/node"
  rm -rf "$tmp_tgz" "${CACHE_DIR}/node-extract"
  print "${CACHE_DIR}/node/bin/node"
}

NODE_BIN=$(find_compatible_node || true)
if [[ -z "$NODE_BIN" ]]; then
  NODE_BIN=$(ensure_portable_node)
fi

export PATH="${NODE_BIN:h}:${PATH}"
say \
  ">>> 正在启动澄镜 Verra 图形化安装助手（使用 ${NODE_BIN}）..." \
  ">>> Launching Verra Setup Assistant (using ${NODE_BIN})..."
exec "$NODE_BIN" "${SCRIPT_DIR}/server.mjs" --root "$ROOT_DIR" "$@"
