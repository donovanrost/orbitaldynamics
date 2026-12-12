#!/usr/bin/env bash
set -euo pipefail
weather=${1:?supply SW-All.csv}
here=$(cd "$(dirname "$0")" && pwd)
root=$(git -C "$here" rev-parse --show-toplevel)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/synthetic"
python3 "$here/weather_input.py" "$here/synthetic_weather.csv" 2020-01-25 "$work/synthetic" --all
for date in 2019-12-01 2024-05-10; do
  mkdir -p "$work/$date"
  python3 "$here/weather_input.py" "$weather" "$date" "$work/$date"
  (cd "$root/packages/orbital_astro" && mix run "$here/sun_input.exs" "$date" "$work/$date/sun.csv")
done
docker run --rm --platform linux/arm64 --cpus 2 --memory 2g -v "$here:/src:ro" -v "$work:/data" \
  -v "$here/../orekit_13_1_7_j2_drag_envelope:/envelope:ro" \
  docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237 \
  sh -euc 'cd /tmp
    while read -r hash url name; do
      curl -fsSL "$url" -o "$name"
      echo "$hash  $name" | sha256sum -c -
    done < /envelope/dependencies.lock
    javac --release 21 -cp "/tmp/*" -d /tmp /src/MsisArcReference.java
    java -Xmx1300m -cp "/tmp:/tmp/*" MsisArcReference /data/synthetic
    java -Xmx1300m -cp "/tmp:/tmp/*" MsisArcReference /data/2019-12-01 2019-12-01 250
    java -Xmx1300m -cp "/tmp:/tmp/*" MsisArcReference /data/2024-05-10 2024-05-10 400'
for date in 2019-12-01 2024-05-10; do
  cp "$work/$date/partials.csv" "$here/$date-partials.csv"
  cp "$work/$date/arc.csv" "$here/$date.csv"
done
cp "$work/synthetic/lookup.csv" "$here/lookup.csv"
