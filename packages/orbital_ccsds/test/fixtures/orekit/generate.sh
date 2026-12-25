#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
pkg="$(cd "$here/../../.." && pwd)"
baseline="$pkg/../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_itrf_eop_mission_baseline"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/jars" "$work/data"
for entry in dependencies:jars data:data; do
  while read -r hash url file; do
    path="$work/${entry#*:}/$file"
    curl -fsSL --retry 2 "$url" -o "$path"
    echo "$hash  $path" | shasum -a 256 -c -
  done < "$here/${entry%:*}.lock"
done
python3 "$here/prepare.py" "$baseline/reference-output.json" "$work/physical.kvn"
image=docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237
run_exchange() {
  docker run --rm --platform=linux/arm64 -w /work -v "$work:/work" -v "$here/..:/fixtures" "$image" sh /fixtures/orekit/exchange.sh "$1"
}
run_exchange generate
(cd "$pkg" && mix run dev/encode_orekit.exs)
run_exchange verify
(cd "$pkg/../orbital_artifact" && mix orbital.dataset.seal --check "$here")
