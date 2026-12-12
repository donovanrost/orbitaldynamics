#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
data=$(mktemp -d)
trap 'rm -rf "$data"' EXIT
elixir "$here/synthetic.exs" --gravity-fixture "$data/synthetic.gfc"
cp "$here/goce20.gfc" "$data"
cp "$here/../orekit_13_1_7_itrf_eop_mission_baseline/finals2000A.all" "$data"
cp "$here/../orekit_13_1_7_j2_drag_envelope/dependencies.lock" "$data"
docker run --rm --platform linux/arm64 --cpus 2 --memory 2g -v "$here:/src" -v "$data:/data:ro" \
  docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237 \
  sh -euc 'cd /tmp
    while read -r hash url name; do
      curl -fsSL "$url" -o "$name"
      echo "$hash  $name" | sha256sum -c -
    done < /data/dependencies.lock
    javac --release 21 -cp "/tmp/*" -d /tmp /src/GravityReference.java
    java -Xmx1400m -cp "/tmp:/tmp/*" GravityReference /data /tmp/spot.csv /tmp/orbit.csv /tmp/tight.csv
    cp /tmp/spot.csv /tmp/orbit.csv /tmp/tight.csv /src'
shasum -a 256 "$data/synthetic.gfc" | cut -d ' ' -f 1 > "$here/synthetic.sha256"
