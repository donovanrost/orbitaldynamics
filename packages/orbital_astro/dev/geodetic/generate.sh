#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
lock=../../../orbital_evidence/priv/validation/event_search_orekit/dependencies.lock
docker run --rm --platform=linux/arm64 -v "$PWD:/src:ro" -v "$(realpath "$lock"):/dependencies.lock:ro" \
  docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237 sh -euc '
  cd /tmp
  while read -r sha url filename; do
    curl -fsSL "$url" -o "$filename"
    echo "$sha  $filename" | sha256sum -c - >&2
  done < /dependencies.lock
  javac -cp "*" -d . /src/SiteReference.java
  java -cp ".:*" SiteReference
'
