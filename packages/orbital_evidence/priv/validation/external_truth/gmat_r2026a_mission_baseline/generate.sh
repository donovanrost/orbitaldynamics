#!/bin/sh
set -eu
out=${1:?supply the output report path}
here=$(cd "$(dirname "$0")" && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/orbital-gmat
mkdir -p "$cache"
work=$(mktemp -d "$cache/run.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
archive=gmat-ubuntu-x64-R2026a.tar.gz
sha=fe124b4a606b2e3b704a6fbb1c37b87598d5df0d18cb661c304b5f60074a7754
if [ ! -f "$cache/$archive" ]; then
  curl -fLsS --retry 2 "https://downloads.sourceforge.net/project/gmat/GMAT/GMAT-R2026a/$archive" -o "$work/download"
  mv "$work/download" "$cache/$archive"
fi
(cd "$cache" && echo "$sha  $archive" | shasum -a 256 -c -)
(
  cd "$here"
  for file in case.properties finals2000A.all; do
    cmp "$file" "../orekit_13_1_7_itrf_eop_mission_baseline/$file"
  done
  LC_ALL=C python3 render.py "$work"
  for file in mission.script mission.cof eop.dat; do cmp "$file" "$work/$file"; done
)
tar -xzf "$cache/$archive" -C "$work"
mkdir "$work/out"
docker run --rm --network none --platform linux/amd64 \
  -v "$work/GMAT/R2026a:/g" -v "$here:/case:ro" -v "$work/out:/out" -w /g \
  ubuntu:22.04@sha256:f8094bc50f643efc04935a4bc01e4050c7e117cfaefc6653c8215aa876f7762f \
  sh -ec 'sha256sum -c /case/data.sha256; cd bin; ./GmatConsole -s /case/startup.txt -r /case/mission.script' >"$work/log" 2>&1 || { cat "$work/log"; exit 1; }
grep -q 'Mission run completed' "$work/log" || { cat "$work/log"; exit 1; }
test "$(wc -l < "$work/out/states.txt")" -eq 25
cp "$work/out/states.txt" "$out"
