# Replay a simulated single-use observation

This standalone host application uses only the portable
[shadow library](../../crates/orbital_resources_shadow_observation/src/continuity.rs)
and caller-owned simulated storage. Each history starts from the original grant.
A cut loses volatile state. A restart checks the stored image against independent
generation and time evidence. Reconnection inspects the current session without
resetting it. Nothing sends commands or updates actual resources.

From the repository root, with Rust 1.91 or later and a host linker, run

```sh
root=$PWD
work=$(mktemp -d)
cp -R examples/shadow_continuity_consumer/src "$work/"
cp examples/shadow_continuity_consumer/Cargo.toml.in "$work/Cargo.toml"
cp packages/orbital_resources/test/fixtures/shadow_observation/{replay.bin,histories.txt} "$work/"
cd "$work"
echo "orbital_resources_shadow_observation = { path = \"$root/crates/orbital_resources_shadow_observation\" }" >> Cargo.toml
cargo generate-lockfile --offline
cargo run --release --locked --offline > actual.txt
cmp histories.txt actual.txt
cargo run --release --locked --offline -- demo after restart nominal
cargo test --release --locked --offline -- --nocapture
```

For a pinned Git run use a fresh directory and replace the dependency and
lockfile commands with

```sh
rev=$(git -C "$root" rev-parse HEAD)
echo "orbital_resources_shadow_observation = { git = \"file://$root\", rev = \"$rev\" }" >> Cargo.toml
cargo fetch
```

The first argument names an independent scenario. Remaining arguments are
catalogue ids or the fault and restart operations in
[the hand histories](../../packages/orbital_resources/test/fixtures/shadow_observation/histories.txt).
With no arguments the app checks every line. The demo interrupts after both
writes. Restart succeeds and the next assessment reports consumed (128),
even though the interrupted attempt released nothing. See the
[protocol and trust assumptions](../../packages/orbital_resources/docs/shadow_continuity.md).
