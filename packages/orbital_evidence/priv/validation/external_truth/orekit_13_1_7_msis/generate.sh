#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
base="$here/../orekit_13_1_7_j2_drag_envelope"
docker run --rm --platform linux/arm64 --cpus 2 --memory 2g -v "$here:/msis" -v "$base:/envelope:ro" \
  docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237 \
  sh -euc '
    cd /tmp
    while read -r hash url name; do
      curl -fsSL "$url" -o "$name"
      echo "$hash  $name" | sha256sum -c -
    done < /envelope/dependencies.lock
    javac --release 21 -cp "/tmp/*" /msis/MsisKernelReference.java -d /tmp
    java -cp "/tmp:/tmp/*" MsisKernelReference /tmp/kernel.csv
    cp /tmp/kernel.csv /msis/kernel.csv
  '
