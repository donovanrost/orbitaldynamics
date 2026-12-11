#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
base="$here/../orekit_13_1_7_j2_drag_envelope"
docker run --rm --platform linux/arm64 --cpus 2 --memory 2g -v "$here:/stm" -v "$base:/envelope:ro" \
  docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237 \
  sh -euc '
    cd /tmp
    while read -r hash url name; do
      curl -fsSL "$url" -o "$name"
      echo "$hash  $name" | sha256sum -c -
    done < /envelope/dependencies.lock
    javac --release 21 -cp "/tmp/*" -d /tmp /stm/GenerateMatrices.java
    java -cp "/tmp:/tmp/*" GenerateMatrices /envelope/case.properties /tmp/reference.csv
    cp /tmp/reference.csv /stm/reference.csv
  '
