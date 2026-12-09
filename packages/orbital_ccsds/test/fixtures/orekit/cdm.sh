#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
pkg="$(cd "$here/../../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/jars" "$work/data"
for pair in dependencies:jars data:data; do
  while read -r hash url file; do
    path="$work/${pair#*:}/$file"
    curl -fsSL --retry 2 "$url" -o "$path"
    echo "$hash  $path" | shasum -a 256 -c -
  done < "$here/${pair%:*}.lock"
done
(cd "$pkg" && mix run dev/cdm_reference.exs "$work")
image=docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237
docker run --rm --platform linux/arm64 -w /work -v "$work:/work" -v "$here:/oracle:ro" "$image" sh -ec '
  javac -cp "jars/*" -d . /oracle/CdmReference.java
  for f in b1c2-*.kvn b1c2-4.xml p11-1.kvn p11-2.kvn alternate.kvn; do
    java -cp ".:jars/*" CdmReference "$f" > "$f.json"
  done'
mv "$work/alternate.kvn.json" "$work/p11-3.kvn.json"
for reference in "$work"/*.json; do
  cmp "$reference" "$here/../cdm/orekit/$(basename "$reference")"
done
