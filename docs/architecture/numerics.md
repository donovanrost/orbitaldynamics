# Scientific computing for Ortzi

## Decision for review

Start with **typed physical inputs, an ordinary double-precision call and
explicit analysis operations**. Share small expressions wherever arithmetic
is smooth. Keep the data layout and numerical library behind the call. The
[backend experiment](experiments/comparison/README.md) supports this choice
for a point mass. The battery example shows why a derivative request needs
its own outcome even when the physical state is well-defined.

This is a design proposal. Production APIs and the workspace dependency
policy are unchanged. The choice to make first is which physical questions
the interface promises to answer. A solver or matrix library can be selected
independently after the interface trials.

### What the caller can ask

The following sketch illustrates the proposed contract. These names are
provisional and the snippet is not a published Rust API.

```rust
let state = orbit.propagate(duration)?;
let a = gravity.acceleration(&state)?;
let gradient = gravity.position_jacobian(&state)?;
let bounds = gravity.enclose(&position_box)?;
```

The ordinary developer needs only the first line. The state carries its
epoch, origin, frame, position and velocity. The force model binds its
parameters explicitly. A position Jacobian maps a displacement in that
frame to an acceleration change at a fixed epoch, velocity and parameter
set. Its entries have units of inverse seconds squared. A bounding box
has the same frame and epoch obligations. Requesting a gradient or a bound
must identify an unsupported model, a singular domain, a nondifferentiable
point or an inconclusive enclosure as appropriate. A zero derivative is a
valid physical answer and must never stand for a missing capability.

Use separate capabilities so a custom model that supplies only acceleration
can still participate in a nominal solve. Expose specialized evaluation of
a smooth law to authors of new models. Test that extension with a second
independent force before making a shared scalar interface public.

### Choices by execution environment

| Concern | First choice | Evidence needed to change it |
| --- | --- | --- |
| Portable calculations | Fixed storage, caller-owned scratch, typed interfaces and explicit precision per kernel. Preserve existing arithmetic where exact replay is required. | Link for the target, measure memory and timing, and repeat the nominal, refusal and precision cases. The selected num-dual configuration requires std. |
| Ordinary host analysis | Concrete f64 calls. Keep fixed arrays or the existing types in small kernels. | Compare a fixed-matrix backend using actual frame and covariance operations, including conversions. The earlier Thumb check covers compilation only. |
| Specialist host analysis | Compare forward derivatives with independent analytic formulas. Keep num-dual as a host candidate behind an adapter. | Evaluate reverse mode for a scalar objective with many inputs. Require separate tests for event-time derivatives, replay cost and peak storage. |
| Large host problems | Preserve the current [fit solver](../../crates/orbital_estimation_fit/src/lib.rs) and caller-controlled parallelism. | Compare blocked QR against a serial library configuration on real arcs, including rank loss, layout conversion and covariance recovery. Require end-to-end measurements before adding generated or accelerated kernels. |
| Reference and bounds | Independent high-precision references and explicit enclosure requests. | Establish outward rounding for all operations and input conversions before extending beyond the demonstrated domain. Verify arbitrary precision in a real Rust caller separately. |

### Solver behavior to preserve or establish

- **Integration.** Match the [existing stage interface](../../crates/orbital_astro_numerical/src/lib.rs).
  A trial may revisit an epoch. Hold irreversible effects until a step is
  accepted. Report the last accepted state and distinguish provider failure,
  nonfinite results, step underflow, exhausted steps and exhausted history.
  A local force derivative alone cannot predict a changed event time.
- **Interpolation.** Bind each segment to an origin, time scale, frame and
  coverage interval. Specify which segment owns a shared endpoint. Preserve
  stored endpoint states. Reject extrapolation, gaps or ambiguous times
  unless a documented policy explicitly resolves them.
- **Events.** Bracket a crossing on a continuous segment and retain the
  bracket, direction, residual and time tolerance. Handle jumps on either
  side of a reset. An absent sign change alone cannot rule out tangency.
  Distinguish a proven absence from an unresolved search. Fix tie order
  and commit a simultaneous effect once across restarts.
- **Failure and replay.** Keep the original cause, stage and observation
  index when available. A backend switch cannot silently change acceptance
  or retry order. Declare continuous tolerances before comparison and check
  build identity, discrete outcomes and accepted events exactly using the
  [independent checks](experiments/README.md#independent-checks-before-comparing-backends).

### Recommended boundary

Own the meaning of a physical state and the contract of each operation. Evaluate existing libraries behind those interfaces. Keep a concrete, documented double-precision entry point for ordinary orbit propagation. An advanced caller should select the arithmetic when constructing the evaluation, then reuse the same acceleration law. A basic caller should never need to choose a matrix layout, supply a derivative seed or import a third-party scalar trait.

An initial split worth testing is a checked physical input, a small smooth arithmetic expression and an explicit validity result. Preserve units and frame direction through the public interface. Require only the arithmetic used by the expression. A square root, a comparison and a checked division impose different requirements. Overlapping intervals can make a comparison inconclusive. Dynamically sized derivatives may need owned storage. Arbitrary precision requires explicit precision and rounding. Requiring every scalar to implement `Copy` and a total order would exclude useful representations. Keep the [gravity prototype](experiments/gravity.rs) trait private to the experiment.

Keep validation, event and refusal policy separate from the smooth expression. Derivatives of a force at a fixed state have a different meaning from derivatives of the result of an adaptive integration. The latter requires decisions about accepted steps, event time, resets and discontinuities. Document which function is differentiated and which quantities are held fixed. Keep discrete scheduling and policy decisions explicit.

## Candidate evidence

The versions below describe candidate releases. The isolated matrix check below ran locally. The separate [gravity experiment](experiments/README.md) uses no third-party packages. No third-party library has been admitted to the workspace.

| Concern | Candidate and evidence | Provisional choice |
| --- | --- | --- |
| Physical quantities | [uom 0.38](https://github.com/iliekturtles/uom/blob/master/Cargo.toml) offers selectable storage and standard library support. It distinguishes [temperature intervals](https://github.com/iliekturtles/uom/blob/master/src/si/temperature_interval.rs) and marks [torque](https://github.com/iliekturtles/uom/blob/master/src/si/torque.rs) with an angle kind. [quantity 0.16](https://github.com/itt-ustutt/quantity/blob/master/Cargo.toml) has a dedicated dual-number feature. Both declare MIT or Apache-2.0. | Compare uom on bounded inputs with quantity on a host sensitivity case. Reject designs that require stripping units at every operation. Keep origin, frame direction and distinct meanings such as delivered versus offered service in domain types. |
| Fixed linear algebra | [nalgebra 0.35](https://github.com/dimforge/nalgebra/blob/dev/Cargo.toml) declares Apache-2.0, Rust 1.89 and separate standard library and math features. | Compare fixed arrays and fixed matrices for actual consumers. Adding this release to the dependency closure of the existing Rust 1.86 orientation caller would raise its minimum. Avoid exposing a backend type across library families until version compatibility is resolved. |
| Large host solves | [faer 0.24.4](https://github.com/sarah-quinones/faer-rs/blob/main/faer/Cargo.toml) declares MIT and enables Rayon by default. | Compare a serial configuration with the existing blocked QR fit. Include row-major input conversion, whitening, covariance recovery and rejection order in the comparison. Leave concurrency with the caller. |
| Automatic differentiation | [num-dual 0.16](https://docs.rs/num-dual/0.16.0/num_dual/) supports Jacobians and Hessians. Its [manifest](https://github.com/itt-ustutt/num-dual/blob/master/Cargo.toml) declares MIT or Apache-2.0 and defaults to nalgebra. Rust's [reverse-mode API](https://doc.rust-lang.org/stable/std/autodiff/attr.autodiff_reverse.html) is experimental and requires nightly. | Start with fixed-width forward derivatives for a few state inputs on the host. Compare reverse mode in an isolated study for a single objective with many inputs. Keep nightly out of the default toolchain. |
| High precision | [Astro-float](https://github.com/stencillogic/astro-float) declares MIT and [exposes rounding and precision](https://docs.rs/astro-float/0.9.6/astro_float/). [Rug](https://docs.rs/rug/latest/rug/) uses GMP and MPFR and declares LGPL-3.0-or-later. | Evaluate Astro-float as an optional host arithmetic provider. Use an independently formulated MPFR reference in a separate verification program. Check redistribution and native build obligations before selecting any shipping dependency. |
| Validated bounds | [inari](https://github.com/unageek/inari#supported-platforms) documents AArch64 and Haswell or newer x86-64 support. Its [MIT manifest](https://github.com/unageek/inari/blob/master/Cargo.toml) defaults to GMP. | Evaluate only on qualified host CPUs. Inventory required operations with GMP disabled. Check rounding and domain handling for every operation, including unit conversion. Exclude Thumb from this claim. |

## Reproduced fixed-matrix check

A separate Rust 2021 library named `ortzi-static-check` at version `0.0.0` used the following dependency from the local Cargo cache.

```toml
[dependencies]
nalgebra = { version = "=0.33.3", default-features = false, features = ["libm"] }
```

Use this complete `src/lib.rs` for the check.

```rust
#![no_std]
use nalgebra::{SMatrix, SVector};
pub fn rotate(m: SMatrix<f64, 3, 3>, v: SVector<f64, 3>) -> (SVector<f64, 3>, f64) {
    let w = m * v;
    (w, w.norm())
}
```

Run outside the workspace with dependencies already provisioned.

```sh
cargo +1.100.0 check --offline --target thumbv7em-none-eabihf
cargo +1.91.0 check --offline --locked
cargo +1.86.0 check --offline --locked
cargo +1.100.0 tree --offline --locked -e features --target thumbv7em-none-eabihf
```

All three checks passed. The host was `aarch64-apple-darwin`. The eleven resolved packages included `libm 0.2.16`, the build dependency `autocfg 1.5.2` and the procedural macro `paste 1.0.15`. The lockfile SHA-256 was `cd1e1f1d812bf0aa1a415577a35d688210949ebfd8952dc5e1088d4c6c0a3f1f`. Re-resolving from another cache can change transitive versions. This establishes type checking only. Final linking, allocation, stack, arithmetic equivalence and runtime remain unmeasured. Repeat with the exact release selected for evaluation.

## Discriminating experiments

1. **Physical semantics.** Compile equivalent examples using each candidate and a minimal typed-array baseline. Require metre and kilometre inputs to give matching physical answers. Reject energy plus torque, addition of absolute temperatures and a reversed static frame transform at compile time. Reject mismatched dynamic frames and epochs at construction. Check rotating-frame velocity against a nonzero transport term. Inspect diagnostics from the perspective of a downstream caller.
2. **Smooth sensitivities.** Use one point-mass law at a displacement of `[6000, 3000, 2000]` km with a supplied gravitational parameter. Its norm is exactly 7000 km. Compare the full spatial Jacobian with the analytic gradient. Along the radial scaling `r(t) = (1 + t) r` for dimensionless `t` near zero, acceleration scales as `(1 + t)^-2`. The first and second derivatives at zero must equal `-2a` and `6a`. Check position derivatives in inverse seconds squared and verify the factor of 1000 when changing only the input coordinate unit. Compare independently evaluated 128- and 256-bit results with explicitly rounded single and double precision inputs.
3. **Bounds and branches.** Perturb each position component by ±1 km. Bound the squared norm using outward-rounded component squares and sums, prove a positive lower radius and enclose each acceleration component. Return an explicit failure or inconclusive result for a box containing the origin. Probe a second domain with a lossless 100 Wh battery starting at 90 Wh for one hour. Below 10 W of net charging the stored energy changes by 1 Wh per additional watt. Above 10 W the slope is zero. At the threshold demand a declared one-sided or undefined derivative. Evaluate an interval straddling the threshold against both regimes.
4. **Admission.** Freeze per-case tolerances and discrete decisions before comparison. Measure release builds against the existing scalar path with the same inputs and compiler flags. Record binary size, stack, allocations, elapsed time and residuals. For Thumb, link a minimal caller and inspect its memory map. For any ground switch compare local and two-worker replay, failure ordering and retry. Preserve the current implementation for rollback.

Before adoption, review the full feature and license graph, maintenance, target support, reproducible offline provisioning and the workspace audit together. Keep experiments isolated until that review. No execution or flight authority follows from a build result.
