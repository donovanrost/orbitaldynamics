# Regulated power replay

From the repository root run `tools/check_rust_consumers` for path dependencies
or `tools/check_rust_consumers --git` for a pinned local revision. The script
creates a downstream project from Cargo.toml.in and checks the dependency tree.
After provisioning, Cargo runs offline with Rust 1.91 or newer and a host linker.

The [example](src/main.rs) uses synthetic data in one inertial frame. A
30-second interval starts at J2000 TAI. Geometry is sampled at 15 seconds.
The 10 W mode demand includes a 2 W heater, with another 1 W of phase load.
A rated panel produces 400 W. A regulated string with one partly shaded
group produces about 6.83 W at 301 K, discharging a 298 K cell.
The final case replaces both models with a metered source and a lossless
capacitor. A discarded proposal leaves the meter and capacitor untouched.
See [power replay](../../docs/rust.md#power-loop) for coupling and restart.
