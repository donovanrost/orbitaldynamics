#!/bin/sh
# Compile outside the repository. Ground replay is optional for Rust-only users.
set -eu
cd "$(dirname "$0")"
here=$PWD
root=$(cd ../../../.. && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir "$out/src"
ln -s "$root/crates" "$out/crates"
cp manifest.toml "$out/Cargo.toml"
cp quantities.lock "$out/Cargo.lock"
cp ../gravity.rs lib.rs physics.rs main.rs "$out/src/"
cd "$out"
export CARGO_BUILD_JOBS=2
if [ "${1:-}" = --fetch ]; then
    cargo +1.100.0 fetch --locked
    shift
fi
for version in 1.91.0 1.100.0; do
    rustup run "$version" rustc -Vv
    export CARGO_TARGET_DIR="$out/$version/target"
    mkdir -p "$version"
    cargo "+$version" build --offline --locked --release
    (
        cd "$version"
        target/release/quantity-study
        version=$version sh "$here/probes.sh"
        if [ "${1:-}" = --ground ]; then
            fixtures=$PWD
            cd "$root/packages/orbital_resources"
            MIX_ENV=test mix run --no-compile --no-start "$here/ground.exs" "$fixtures"
        fi
    )
done

thumb() {
    cargo +1.100.0 check --lib --offline --locked --no-default-features \
        --target thumbv7em-none-eabihf "$@"
}
thumb
thumb --features units
if thumb --features host >thumb.log 2>&1; then
    echo "Reassess quantity on Thumb. Its host dependency now compiles."
    exit 1
fi
grep -F 'error[E0463]: can' thumb.log | grep -F 'find crate for `std`' || { cat thumb.log; exit 1; }
grep -F 'could not compile `num-traits`' thumb.log
echo "Expected host-only dependency failure confirmed"
