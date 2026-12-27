#!/usr/bin/env bash
set -euo pipefail
source_dir="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
image="docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237"
if [[ -n "${JARS:-}" ]]; then
  cp "$JARS"/*.jar "$work/"
fi
docker run --rm --platform linux/arm64 -v "$source_dir:/source:ro" -v "$work:/work" -w /work "$image" sh -euc '
  while read -r checksum url filename; do
    test -f "$filename" || curl -fsSL "$url" -o "$filename"
    printf "%s  %s\n" "$checksum" "$filename" | sha256sum -c -
  done < /source/dependencies.lock
  javac --release 21 -cp "*" -d . /source/CrosslinkReference.java
  java -cp ".:*" CrosslinkReference > edges.txt
'
cp "$work/edges.txt" "$source_dir/edges.txt"
