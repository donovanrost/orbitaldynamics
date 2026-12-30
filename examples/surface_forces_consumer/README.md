# Prepared Earth drag and solar pressure

Copy [main.rs](src/main.rs) into a Cargo application with this dependency,
substituting the repository URL and a full revision.

```toml
[dependencies]
orbital_astro_surface_forces = { git = "<repository URL>", rev = "<commit>" }
```

Run `cargo fetch` and then `cargo run --locked --offline` with Rust 1.91
or later. All positions and velocities are supplied. The three stages
sample sunlight, penumbra and umbra on the same Earth orbit. The program
checks density, drag, the direction of the velocity derivative, visible
fraction, contact signs, shadowed acceleration and invalid states.

See [model conventions and replay](../../docs/rust.md#prepared-drag-and-solar-pressure)
for the scalar arc, independent checks and known limits. These evaluations
do not search for events or advance the orbit.

For a shared stage, use the [body gravity fixtures](../body_gravity_consumer/README.md).
The analytic fit at TDB 0 and the DE440s excerpt at TDB 820497600 reproduce
the corresponding scalar Sun positions. Bind the Sun once for pressure and
third-body gravity and evaluate at the absolute stage time.
