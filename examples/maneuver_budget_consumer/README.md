# Budget a simulated transfer

Run `tools/check_rust_consumers` at the repository root. Use
`tools/check_rust_consumers --git` to provision the committed revision locally.
Both run the [application](src/main.rs) offline after provisioning. For a separate
Cargo application, copy the source and add only `orbital_maneuver_design_budget`
by path to [the library](../../crates/orbital_maneuver_design_budget) or by
pinned Git revision. Use Rust 1.91 or later and a host linker.

The [ground case](../../packages/orbital_maneuver_design/test/support/budget_transfer.ex)
solves a transverse injection at scenario epoch zero from a labelled J2000
estimate. It uses the [targeting example's](../maneuver_targeting_consumer/README.md)
orbit and control bounds with a different engine and mass budget. The four
canted synthetic jets deliver 216.658 s effective specific impulse. The tank
holds 71 kg including 1 kg reserved alongside 29 kg dry mass.

The application replays the solved magnitude and checks it independently
against transfer energy. The inferred 36,967.63 s is an equivalent flow
duration. It grants no firing authority. The 68.53908 kg charge leaves
1.46092 kg usable. A separate run first allocates 10 kg. Repricing the
impulse at 90 kg then requires 61.68518 kg against 60 kg available. The
refused row leaves all unit impulses, consumed mass and reserves unchanged.

See [limits and ground verification](../../docs/rust.md#maneuver-budget-replay)
for the independent coast, finite-duration checks and explicit retry.
