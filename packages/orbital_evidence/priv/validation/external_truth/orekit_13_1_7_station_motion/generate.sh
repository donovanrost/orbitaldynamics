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
    curl -fsSL https://raw.githubusercontent.com/CS-SI/Orekit/13.1.7/src/test/resources/tides/tab7.3a-Dehant.txt -o dehant.txt
    echo "62ea8fb415f9e2c9e467754125c07b34d664a763c911e6a244620ea279e9d56a  dehant.txt" | sha256sum -c -
    javac --release 21 -cp "/tmp/*" -d /tmp /case/MotionReference.java
    java -cp "/tmp:/tmp/*" MotionReference /data /case/reference.csv'
