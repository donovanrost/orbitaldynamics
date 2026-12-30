# Adaptive gravity coast

Copy [main.rs](src/main.rs) into an edition 2024 application with Rust 1.91
or later and pin both dependencies to the same checkout.

```toml
[dependencies]
orbital_astro_numerical = { git = "<repository URL>", rev = "<commit>" }
orbital_trajectory = { git = "<repository URL>", rev = "<commit>" }
```

After provisioning the sources and lock run `cargo run --locked --offline`.
From this repository use `tools/check_rust_consumers` and
`tools/check_rust_consumers --git` for local path and pinned Git runs.

The example propagates a 7,000 km circular Earth orbit from an explicit
split TDB label. It requests duplicate epochs, checks an exhausted budget
and compares velocity and sampled visibility with analytical motion. The
station rotates uniformly on a sphere. This example does no terrestrial
frame conversion or contact refinement. See the [arc contract](../../docs/rust.md#adaptive-cartesian-arcs).
