#!/bin/sh
# One isolated Cargo project, using only existing workspace library paths.
set -eu
cd "$(dirname "$0")"
here=$PWD
root=$(cd ../../../.. && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir "$out/src"
ln -s "$root/crates" "$out/crates"
cp manifest.toml "$out/Cargo.toml"
cp frames.lock "$out/Cargo.lock"
cp main.rs lib.rs fixtures.rs benchmark.rs "$out/src/"
cd "$out"
export CARGO_BUILD_JOBS=2 CARGO_TARGET_DIR="$out/target"
for version in 1.91.0 1.100.0; do
    rustup run "$version" rustc -Vv
    cargo "+$version" run --locked --offline --release --bin frame-study >"$version.txt"
    cat "$version.txt"
    if [ "${1:-}" = --ground ]; then
        (cd "$root/packages/orbital_astro" && MIX_ENV=test mix run --no-compile --no-start \
            "$here/ground.exs" "$out/$version.txt")
    fi
    version=$version sh "$here/probes.sh"
    for caller in station sensor; do
        for keys in raw static-keys mixed-keys dynamic-keys; do
            cargo "+$version" build --quiet --locked --offline --release --bin benchmark --features "bench,$caller,$keys"
            binary=target/release/benchmark
            printf '%s %s %s ' "$version" "$caller" "$keys"
            if [ "$(uname -s)" = Darwin ]; then
                hex=$(otool -l "$binary" | awk '$1=="sectname" {code=($2=="__text")} code && $1=="size" {print $2; exit}')
                printf 'text=%d ' "$hex"
            fi
            "$binary"
        done
    done
done
cargo +1.100.0 check --locked --offline --lib --no-default-features --target thumbv7em-none-eabihf
