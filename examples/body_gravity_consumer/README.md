# Prepared Sun and Moon forces

Copy [src](src) into a Rust 1.91 or later application. Pin the libraries to the same revision.

```toml
[dependencies]
orbital_astro_forces = { git = "<repository URL>", rev = "<commit>" }
orbital_astro_surface_forces = { git = "<repository URL>", rev = "<commit>" }
orbital_astro_ephemeris = { git = "<repository URL>", rev = "<commit>" }
orbital_astro_numerical = { git = "<repository URL>", rev = "<commit>" }
orbital_trajectory = { git = "<repository URL>", rev = "<commit>" }
```

After provisioning the checkout and lock, run `cargo run --locked --offline`.
The repository runs the example and its regression test through
`tools/check_rust_consumers` and `tools/check_rust_consumers --git`.

[Environmental propagation](src/environment.rs) integrates each 6,000 s
arc with point gravity, exponential drag, differential Sun then Moon gravity
and finite-disk pressure. Both arcs have 107 accepted steps, zero rejections,
four continuous contacts and 1,682 derivative calls. The final state checks
allow 1e−6 km and 1e−9 km/s, and contact endpoints allow 2 µs. The
[compact rows](src/arc.csv) contain time, position, velocity, Sun, each
acceleration in force order and their sum. At fixed stages use 2e−13
relative tolerance plus 2e−23 km/s² for pressure and total acceleration.

For an exact same-host comparison, run the [surface capture](../../docs/rust.md#prepared-drag-and-solar-pressure)
and set `ARC_TRACE="$SURFACE_TRACE.arc"` for `cargo test --release --locked --offline -- --include-ignored`
in the provisioned example. The capture also produces `$SURFACE_TRACE.arc.csv`.
Use the same prepared coefficients and math profile when comparing bits.

The separate gravity replay inputs are selected scalar DOP853 stages, including the first and last calls.
Each 250 kg spacecraft starts at (7000, 0, 0) km with (0, 7.55, 0) km/s
relative to Earth in EME2000. Point gravity and ordered Sun then Moon
differential gravity act for 6000 seconds, with a 60 second output cadence,
60 second maximum step and 4096 retained-step limit. The example replays
the third-body contribution and the combined point-mass and third-body
acceleration at supplied stages. The example-local Dynamics implementation
accepts only J2000 TDB and passes absolute model seconds through unchanged.
It uses the solver’s ordered composition with direct calls and with shared
Sun setup. The ground witness requests the Sun alongside point gravity to
exercise the same shared ordering. The environmental run uses the shared host composition instead.

- [TDB zero](src/0.txt) uses the ground analytic Sun and Moon fits.
- [TDB 820497600](src/820497600.txt) uses selected, signed and rotated
  coefficients derived from the [attributed DE440s excerpt](../../packages/orbital_astro/test/fixtures/ephemeris/README.md).
  Both cases use the trajectory provider's NAIF gm_de440.tpc values.

Run the [capture script](../../packages/orbital_astro/dev/capture_body_stages.exs)
from `packages/orbital_astro` to regenerate the two files with the ground toolchain.

```sh
mix run dev/capture_body_stages.exs ../../examples/body_gravity_consumer/src
```

Each body header gives the decimal target ID, prepared identity, GM (km³/s²)
and inclusive TDB limits. Each grid gives a signed decimal first index, origin,
step, midpoint, radius and descending xyz triples for its single retained record.
Each stage gives absolute TDB seconds since J2000, spacecraft xyz (km), velocity (km/s),
third-body acceleration and the direct and shared total accelerations (km/s²). Floating numbers use hexadecimal
binary64 bits. The replay compares these bits in direct and shared modes.
Ground fit generation may vary across math libraries. Reuse identical prepared
data when comparing evaluators.
