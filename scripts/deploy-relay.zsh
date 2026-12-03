#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

name="${VERRA_WORKER_NAME:-verra}"
if [[ ! "$name" =~ '^[a-z][a-z0-9-]{0,62}$' ]]; then
  print -u2 "Worker 名称只能使用小写字母、数字和连字符"
  exit 2
fi

mkdir -p relay/dist
staging=$(mktemp -d "$PWD/relay/.assets.XXXXXXXX")
trap 'rm -rf "$staging"' EXIT
cp -R web "$staging/app"
cp THIRD_PARTY_NOTICES.md "$staging/app/THIRD_PARTY_NOTICES.md"
if [[ -d relay/dist/app ]]; then
  mv relay/dist/app "$staging/previous"
fi
mv "$staging/app" relay/dist/app

cd relay
wrangler="${VERRA_WRANGLER:-$PWD/node_modules/.bin/wrangler}"
if [[ ! -x "$wrangler" ]]; then
  npm ci --no-audit --no-fund
fi
"$wrangler" deploy --name "$name" "$@"
