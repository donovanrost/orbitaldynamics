# Prepared Sun and Moon forces

Copy [src](src) into a Rust 1.91 or later application. Pin all three libraries to the same revision.

```toml
[dependencies]
orbital_astro_ephemeris = { git = "<repository URL>", rev = "<commit>" }
orbital_astro_numerical = { git = "<repository URL>", rev = "<commit>" }
orbital_trajectory = { git = "<repository URL>", rev = "<commit>" }
```

After provisioning the checkout and lock, run `cargo run --locked --offline`.
The repository runs the example and its regression test through
`tools/check_rust_consumers` and `tools/check_rust_consumers --git`.

The inputs are selected scalar DOP853 stages, including the first and last calls.
Each 250 kg spacecraft starts at (7000, 0, 0) km with (0, 7.55, 0) km/s
relative to Earth in EME2000. Point gravity and ordered Sun then Moon
differential gravity act for 6000 seconds, with a 60 second output cadence,
60 second maximum step and 4096 retained-step limit. The example replays
the third-body contribution and the combined point-mass and third-body
acceleration at supplied stages. The example-local Dynamics implementation
accepts only J2000 TDB and passes absolute model seconds through unchanged.
It uses the solver’s ordered composition with direct calls and with shared
Sun setup. The ground witness requests the Sun alongside point gravity to
exercise the same shared ordering. It does no integration in Rust.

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
