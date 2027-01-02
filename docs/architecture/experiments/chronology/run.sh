#!/bin/sh
# Run from any directory. No workspace manifest or live time service is used.
set -eu
cd "$(dirname "$0")"
here=$PWD
root=$(cd ../../../.. && pwd)
foundation=$root/packages/orbital_foundation
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir "$out/src"
ln -s "$root/crates" "$out/crates"
cp manifest.toml "$out/Cargo.toml"
cp chronology.lock "$out/Cargo.lock"
cp main.rs lib.rs navigation.rs "$out/src/"
cp "$foundation/test/support/Leap_Second.dat" "$out/"
cd "$out"
digest=6cb6f5d4b819f2e568e25db4b0b26d89dedf031fdffb18bc94d40f4e94e268d7
printf '%s  Leap_Second.dat\n' "$digest" | shasum -a 256 -c -
export CARGO_BUILD_JOBS=2 CARGO_TARGET_DIR="$out/target"
if [ "${1:-}" = --fetch ]; then
    cargo +1.100.0 fetch --locked
    shift
fi
for version in 1.91.0 1.100.0; do
    rustup run "$version" rustc -Vv
    cargo "+$version" run --release --offline --locked >"$version.txt"
    cat "$version.txt"
    if [ "${1:-}" = --ground ]; then
        (cd "$foundation" && MIX_ENV=test mix run --no-compile --no-start \
            "$here/ground.exs" "$out/$version.txt" "$digest")
    fi
done
cmp 1.91.0.txt 1.100.0.txt

thumb() {
    cargo +1.100.0 check --lib --offline --locked --no-default-features \
        --target thumbv7em-none-eabihf "$@"
}
thumb
thumb --features external
