#!/bin/sh
# Run from any directory. All compilation is outside the repository.
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir "$out/src"
cp manifest.toml "$out/Cargo.toml"
cp comparison.lock "$out/Cargo.lock"
cp ../gravity.rs main.rs interval.rs "$out/src/"
cp reference.py "$out/"
cd "$out"
if [ "${1:-}" = --fetch ]; then
    cargo +1.100.0 fetch --locked
fi
for version in 1.91.0 1.100.0; do
    rustup run "$version" rustc -Vv
    cargo "+$version" build --offline --locked --release -j 2
    target/release/scalar-comparison >result
    python3 reference.py result
    grep -E '^(box|battery)' result
done
if [ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ]; then
    # Inspect code and stack prologues for this particular target.
    nm -n target/release/scalar-comparison | grep -E 'scalar_comparison.*(ordinary|enclosure|external_dual|local_jet|gravity)' -A1
    otool -tv target/release/scalar-comparison | awk '
        /^[^0-9a-f].*:$/ { show = /scalar_comparison.*(ordinary|enclosure|external_dual|local_jet|gravity)/; if (show) print }
        show && /sub[[:space:]]+sp, sp|\[sp, .*\]!|[[:space:]]bl[[:space:]]/ {print}'
fi
