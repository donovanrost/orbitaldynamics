# Portable vectors and attitude rotations

Use `Vector3` for Cartesian components and `Quaternion` for raw scalar-first
Hamilton values, including non-unit integrator stages. Keep wheel momenta
in wheel order. Call `UnitQuaternion::checked` to admit a rotation without
changing its sign or bits. The caller supplies frames, units and any square
root needed for projection. A raw product can exceed the admission tolerance
even when both factors passed.

The [arithmetic contract](../../docs/rust_math_conventions.md) gives the
operation order and exceptions. See the [downstream example](../../examples/attitude_simulation_consumer/src/main.rs)
for a hold shared across the controller, wheel plant and host simulator.

The validation method uses an unconditional inline hint. On the software
binary64 Thumb probe with Rust 1.100, an ordinary hint emitted a separate
function returning the checked value even when the caller only needed the
predicate. Its register save was outside the stack auditor's accepted
instructions. Inlining left the auditor unchanged. Recheck both profiles
when changing validation or its callers.

Run `cargo test --locked --offline -p orbital_foundation_rotation` at the
workspace root. The library uses core only and requires Rust 1.91.
