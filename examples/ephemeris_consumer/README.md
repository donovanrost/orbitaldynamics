# Replacing an orbit provider

Copy [main.rs](src/main.rs) into a Rust 1.91 or later application and pin
all three dependencies to the same revision.

```toml
[dependencies]
orbital_orientation = { git = "<repository URL>", rev = "<commit>" }
orbital_trajectory = { git = "<repository URL>", rev = "<commit>" }
orbital_events_access = { git = "<repository URL>", rev = "<commit>" }
```

After provisioning the checkout and lock, run `cargo run --locked --offline`.
The repository checks both path and pinned Git builds with
`tools/check_rust_consumers` and `tools/check_rust_consumers --git`.

The example builds a typed orientation table and checks a terrestrial
report without encoding bytes. The same sweep reads positions from a cubic UTC timeline, a local phased
orbit, dated access anchors, a downstream straight-line model and three
isolated observations. Only providers with velocity can enter the speed
calculation. Both consumers bind EME2000 and the expected clock before
querying. The observations have a gap even within their closed bounds.

The equal coordinates in this synthetic example test the interpolants.
Dating the local orbit for physical rotation would require a supplied
origin and scale. See the [clock and coverage rules](../../docs/rust.md#orbit-queries).
