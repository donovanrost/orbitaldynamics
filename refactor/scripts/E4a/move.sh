#!/bin/sh
# Usage: move.sh <target_pkg> <relpath under packages/orbital_core>...
# git mv each path into the same relative location in the target package.
set -e
t=$1; shift
for f in "$@"; do
  src=packages/orbital_core/$f
  dst=packages/$t/$f
  mkdir -p "$(dirname "$dst")"
  git mv "$src" "$dst"
done
