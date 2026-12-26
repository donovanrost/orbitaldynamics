#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
data="$here/../orekit_13_1_7_itrf_eop_mission_baseline"
docker run --rm --platform linux/arm64 -v "$here:/case" -v "$here/../../../../../orbital_astro/test/fixtures/station_motion:/inputs:ro" -v "$data:/data:ro" \
  docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237 \
  sh -euc 'cd /tmp
    while read -r hash url name; do
      curl -fsSL "$url" -o "$name"
      echo "$hash  $name" | sha256sum -c -
    done < /data/dependencies.lock
    javac --release 21 -cp "/tmp/*" -d /tmp /case/TideReference.java
    java -cp "/tmp:/tmp/*" org.orekit.forces.gravity.TideReference /data /case/reference.csv'
