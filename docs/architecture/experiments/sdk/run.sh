#!/bin/sh
# Stage real path dependencies in a temporary workspace outside the repository.
set -eu
cd "$(dirname "$0")"
here=$PWD
lint=${1:-}
root=$(cd ../../../.. && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
ln -s "$root/crates" "$out/crates"
mkdir "$out/study"
cd "$out/study"
export CARGO_BUILD_JOBS=2 CARGO_TARGET_DIR="$out/target"
cat > Cargo.toml <<'TOML'
[workspace]
members = ["frame-study","orbit-model","orbit-sdk","baseline","direct","simple"]
resolver = "3"
TOML

package() {
    name=$1
    shift
    mkdir -p "$name/src"
    {
        printf '[package]\nname = "%s"\nversion = "0.0.0"\nedition = "2024"\npublish = false\n[dependencies]\n' "$name"
        for dep do
            case $dep in
                orbital_*) path="../../crates/$dep" ;;
                *) path="../$dep" ;;
            esac
            printf '%s = { path = "%s" }\n' "$dep" "$path"
        done
    } > "$name/Cargo.toml"
}
package frame-study orbital_foundation_rotation
package orbit-model frame-study orbital_trajectory orbital_astro_numerical
package orbit-sdk orbit-model frame-study orbital_astro_numerical
package baseline orbital_astro_numerical
package direct orbit-model frame-study orbital_astro_numerical
package simple orbit-sdk
for client in direct simple; do
    printf '\n[features]\npartials = []\n' >> "$client/Cargo.toml"
done
cp "$here/../frames/lib.rs" frame-study/src/lib.rs
cp "$here/../gravity.rs" orbit-model/src/gravity.rs
cp "$here/model.rs" orbit-model/src/lib.rs
cp "$here/sdk.rs" orbit-sdk/src/lib.rs
cp "$here/custom.rs" direct/src/
cat "$here/baseline.rs" "$here/harness.rs" > baseline/src/main.rs
for client in direct simple; do
    cat "$here/$client.rs" "$here/example.rs" "$here/harness.rs" > "$client/src/main.rs"
    cp "$here/checks.rs" "$client/src/"
done

cargo +1.91.0 generate-lockfile --offline
if grep -q '^source =' Cargo.lock; then echo 'unexpected external dependency'; exit 1; fi
for version in 1.91.0 1.100.0; do
    rustup run "$version" rustc -Vv
    cargo "+$version" test --workspace --offline --locked --release
    for mode in routine partials; do
        if [ "$mode" = routine ]; then
            set -- baseline direct simple
            cargo "+$version" build --offline --locked --release --bins
        else
            set -- direct simple
            cargo "+$version" build --offline --locked --release --bins -p direct -p simple --features partials
        fi
        for client do
            cargo "+$version" tree --locked --offline -p "$client" --prefix none --format '{p}' | cut -d' ' -f1 | sort -u
            binary="$out/target/release/$client"
            printf '%s %s %s bytes=%s ' "$version" "$mode" "$client" "$(wc -c < "$binary")"
            if [ "$(uname -s)" = Darwin ]; then
                hex=$(otool -l "$binary" | awk '$1=="sectname" {code=($2=="__text")} code && $1=="size" {print $2; exit}')
                printf 'text=%d ' "$hex"
            fi
            "$binary" > "$client.txt"
            cat "$client.txt"
            grep -E '^(state|field) ' "$client.txt" > "$client.state"
        done
        cmp direct.state simple.state
        if [ "$mode" = routine ]; then
            cp direct.state routine.state
        else
            grep '^field ' direct.state >/dev/null
            head -1 direct.state | cmp routine.state -
        fi
    done
    version=$version sh "$here/probes.sh"
done
cargo +1.100.0 check --offline --locked -p frame-study --target thumbv7em-none-eabihf
if [ "$lint" = --lint ]; then
    cargo +1.100.0 clippy --workspace --all-targets --all-features --offline --locked --no-deps -- -D warnings
fi
