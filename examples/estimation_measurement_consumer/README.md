# Prepared measurement replay

This standalone application reads a [low orbit trial arc](../../packages/orbital_estimation/test/fixtures/measurement_arc.md).
It transforms terrestrial fixes with correlated uncertainty and evaluates
two-way range, integrated rate and downlink angles against four supplied
J2000 states. The trial states are estimates for a linearization. The example
performs no propagation, fitting or control.

Run from the repository root with Rust 1.91 or newer and a host linker.

```sh
root=$PWD
app=$(mktemp -d)
cp -R examples/estimation_measurement_consumer/src "$app/"
cp packages/orbital_estimation/test/fixtures/measurement_arc.txt "$app/"
cp examples/estimation_measurement_consumer/Cargo.toml.in "$app/Cargo.toml"
echo "orbital_estimation_measurement = { path = \"$root/crates/orbital_estimation_measurement\" }" >> "$app/Cargo.toml"
cd "$app"
cargo generate-lockfile --offline
cargo run --locked --offline
```

For a pinned checkout use the [consumer checker](../../tools/check_rust_consumers)
with `--git`. The only transitive library is `orbital_orientation`.

The example checks 22 results in input order, including the disabled row.
It compares values, Cartesian blocks, transformed covariances, original-axis
inverse matrices and source factors within 2e−11 times max(1, absolute
reference) across math libraries. It also removes state samples and checks
the first failing index exactly. These recorded results check compatibility.
[Independent tests](../../crates/orbital_estimation_measurement/tests/physics.rs)
use a linear-motion light-time solution and central differences.
