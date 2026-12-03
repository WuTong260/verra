#!/bin/zsh
set -eu
cd "${0:A:h:h}"

toolchain="${VERRA_RUST_TOOLCHAIN:-$PWD/../work/glass-toolchain}"
if [[ -x "$toolchain/cargo/bin/cargo" && -d "$toolchain/rustup" ]]; then
  export RUSTUP_HOME="$toolchain/rustup" CARGO_HOME="$toolchain/cargo"
  cmake_bin="$toolchain/cmake-package/cmake/data/bin"
  if [[ -x "$cmake_bin/cmake" ]]; then
    export PATH="$cmake_bin:$PATH" CMAKE="$cmake_bin/cmake"
  fi
  exec "$toolchain/cargo/bin/cargo" "$@"
fi
exec cargo "$@"
