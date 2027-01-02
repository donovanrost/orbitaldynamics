#!/bin/sh
# Compile the actual two portable libraries without changing the Cargo workspace.
set -eu
cd "$(dirname "$0")/../../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
toolchain=${1:-1.100.0}
set --
compile() {
    rustup run "$toolchain" rustc --edition 2024 -Dwarnings -O "$@"
}
for crate in orbital_data_storage_recorder orbital_resources_projection; do
    source_file="crates/$crate/src/lib.rs"
    compile --crate-name "$crate" --crate-type rlib "$source_file" -o "$out/lib$crate.rlib" "$@"
    set -- --extern "$crate=$out/lib$crate.rlib"
done
dir=docs/architecture/experiments
export STUDY_BUILD="$(rustup run "$toolchain" rustc -Vv)
$(shasum -a 256 "$dir/gravity.rs" "$dir/evidence.rs" "$dir/check-evidence.sh" crates/orbital_resources_projection/src/lib.rs crates/orbital_data_storage_recorder/src/lib.rs examples/contested_schedule_consumer/src/calendar.txt)"
printf '%s\n' "$STUDY_BUILD"
compile --test "$dir/evidence.rs" "$@" -L "$out" -o "$out/evidence"
"$out/evidence" --nocapture
