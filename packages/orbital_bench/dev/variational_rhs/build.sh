#!/usr/bin/env sh
set -eu
cd "$(dirname "$0")"
cargo build --locked --release
if [ "$(uname -s)" = Darwin ]; then
  cp target/release/libvariational_rhs.dylib target/release/libvariational_rhs.so
fi
