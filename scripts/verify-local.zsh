#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

runtime=$(mktemp -d "${TMPDIR:-/tmp}/verra-verify.XXXXXXXX")
trap 'rm -rf "$runtime"' EXIT
export VERRA_CONFIG_DIR="$runtime"
./scripts/cargo-verra.zsh test --locked --profile ci -p verra-host -p verra-proto "$@"
node --test tests/unit/*.test.mjs
if grep -rn 'glassdesk\.dev' crates web relay/src; then
  print -u2 '发现上游域名引用'
  exit 1
fi
