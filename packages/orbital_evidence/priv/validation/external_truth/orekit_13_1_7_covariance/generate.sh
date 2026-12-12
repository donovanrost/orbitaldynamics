#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
docker run --rm --platform linux/arm64 --cpus 2 --memory 2g -v "$here/..:/truth:ro" -v "$here:/out" \
  docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237 \
  sh -euc '
    cd /tmp
    base=/truth/orekit_13_1_7_j2_drag_envelope
    while read -r hash url name; do
      curl -fsSL "$url" -o "$name"
      echo "$hash  $name" | sha256sum -c -
    done < "$base/dependencies.lock"
    javac --release 21 -cp "/tmp/*" -d /tmp /truth/orekit_13_1_7_j2_drag_stm/GenerateMatrices.java /out/GenerateCovariance.java
    java -cp "/tmp:/tmp/*" GenerateCovariance "$base/case.properties" /out/reference.csv /truth/orekit_13_1_7_itrf_eop_mission_baseline /out/itrf.csv
  '
