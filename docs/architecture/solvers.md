# Numerical methods and orbit models

**Decision.** Share bracketed root refinement first. Astro and Events already
implement the same scalar iteration. Keep adaptive DOP853 in Astro until
another caller needs the method independently of the Cartesian orbit model.
This decision describes a future Rust change. No new library is available yet.

## Family and dependencies

Use **Ebazle** provisionally for a family of numerical solvers. An engineer
should be able to refine a zero of a continuous function without importing
an orbit, clock or vehicle. That is a useful standalone package and release
boundary. [LibreOffice in Basque](https://help.libreoffice.org/latest/eu/text/scalc/01/solver.html)
uses *Ebazlea* for Solver. The term already has that spreadsheet association.
*Zenbaki* suggests number types, *Urrats* suggests integration steps alone
and the loanword *Kalkulu* covers almost any calculation. This is a working
choice. Language review, project and package availability, domains and
trademarks remain unchecked. No name is reserved.

Propose one private host package and import, `ebazle`, in `crates/ebazle/`,
Rust 1.91, owned by `orbital_foundation`. It needs only the standard library.
Use English modules such as `roots` and, if justified later, `integration`.
There is no separate audience yet for a companion crate.

```text
orbital_events_access    → ebazle ← orbital_astro_numerical
orbital_astro_numerical  → orbital_j2
orbital_astro_numerical  → orbital_trajectory → orbital_j2, orbital_orientation
```

Only the first line is new. The [Astro manifest](../../crates/orbital_astro_numerical/Cargo.toml)
has two direct edges. [Gravity and its Dynamics implementation](../../crates/orbital_astro_numerical/src/lib.rs)
explain J2. The Earth view of dense history explains
[trajectory](../../crates/orbital_trajectory/Cargo.toml). Either dependency
calling back into the current solver would create a cycle. Both could use
a dependency-free kernel. Neurri, Denbora, Ardatz, gravity, ephemerides,
matrix packages and execution backends are unnecessary for scalar iteration
or a first-order system in supplied coordinates.

[Mix ownership checks](../../tools/orbital_workspace_tools/test/orbital/workspace/cargo_test.exs)
accept a short primary name with an explicit owner. Both the
[package graph](../../packages.exs) and Mix reach Foundation from
[Events](../../packages/orbital_events/mix.exs) through
[Astro](../../packages/orbital_astro/mix.exs).
[Portable selection](../../tools/check_portable_targets) uses class,
independently of owner. No layer change or prerequisite refactor is needed.
The first move can isolate the duplicate arithmetic behind both existing APIs.

## First delivery — one bracket, two callers

Compare [Astro contact](../../crates/orbital_astro_numerical/src/contact.rs)
with [sampled access](../../crates/orbital_events_access/src/sampled.rs).
Both implement [Chandrupatla's 1997 hybrid method](https://doi.org/10.1016/S0965-9978%2896%2900051-8)
(*Advances in Engineering Software* 28(3), 145–149).
The inverse quadratic interpolation test and fallback to bisection match.
Astro swaps endpoints where Events selects the other endpoint explicitly.
Both pass the new point, the opposite-sign point and the discarded point
to the formula in that order. Sorting the working pair can change rounding.

Illustrative Rust calls below describe the proposed interface. The simple
case solves a dimensionless equation. The caller chooses a tolerance in
the independent variable's units. A universal default would give the same
number different meanings in seconds and radians.

```rust
use ebazle::roots::{refine, Limits, Point};

let limits = Limits { tolerance: 1e-10, max_iterations: 64 };
let zero = refine(Point::new(1., -1.), Point::new(2., 2.), limits,
                  |x| Ok::<_, std::convert::Infallible>(x * x - 2.))?;

// Events supplies projected seconds and previously evaluated degree margins.
let edge = refine(left, right, access_limits, |t| elevation_margin(t))?;
// Astro evaluates a selected margin on the provisional dense segment.
let hit = refine(start, bracket_end, contact_limits, |t| Ok(margins(t)?[j]))?;
```

Use binary64 throughout and preserve the callback's error type. Require
finite coordinates, residuals and positive finite tolerance, a positive
iteration budget and a continuous function on the bracket. Reject nonfinite
samples as a safeguard for new callers. A sign change across a jump
proves nothing about a zero. The caller must split discontinuities and
supply endpoints from the same model.

Keep domain validation ahead of this safeguard, including inside callbacks.
Astro's [margins_at](../../crates/orbital_astro_numerical/src/solver.rs)
rejects nonfinite margins and its candidate check rejects nonfinite endpoint
products with `NumericalOverflow`. Events [elevation](../../crates/orbital_events_access/src/lib.rs)
returns `InvalidInput` for nonfinite range, 90° for zero range and otherwise
clamps the argument of the inverse sine. The mask is bounded at admission.
Verify that the original domain error wins at the same evaluation in each
trace, before a generic refusal could replace it.

1. Use the supplied values without charging evaluations. Return an exact
   endpoint zero first, testing the left endpoint first. Collapse the
   reported bracket to that point. Otherwise reject like signs.
2. Keep the working order. Check that the midpoint advances before testing
   width. At or below tolerance, evaluate the midpoint once even at the
   iteration limit. Otherwise check the budget, clamp the proposed fraction
   away from the ends and fall back to the midpoint on rounded endpoint hits.
3. Count only new callback calls. An exact trial zero collapses the bracket
   and counts that iteration. Normal width termination costs one more call
   than iterations. Return the ordered final endpoints with both residuals,
   estimate with its residual, iterations and evaluations. Reporting costs
   no further evaluations.

**Astro** retains the outer and two mutually exclusive inner margins,
finite product check, crossing candidates and golden-section search for
a negative interior sample. Refine in elapsed seconds with 1 µs tolerance
and 64 iterations. Select the earliest root strictly more than 10 µs from
both ends. A root 5 µs from the start is ignored. Margin evaluations are
separate from derivative counts. A solver breakpoint alone does not publish
an eclipse event.

**Events** groups visible anchors, then refines a rise or set. An excursion
entirely between anchors can be missed. Keep projected seconds for
Chandrupatla and map the result to `Root` times, fractions, both brackets,
degree margins, optional estimate margin and counts. Preserve the separate
linear and fractional bisection paths. The iterative fractional path
credits two initial evaluations and tests half-width. Chandrupatla credits
zero and tests full width. Events validates the caller's limits, including
its cap of 100 iterations.

### Failures and evidence

| Case | Required outcome and existing witness |
| --- | --- |
| Both residuals positive, adjacent floats around 1 with opposite signs, or a huge unresolved bracket | Respectively `NotBracketed`, `EpochResolution` even inside tolerance, and `NotConverged` with iterations and remaining width. Astro's [bracket_failures](../../crates/orbital_astro_numerical/src/contact.rs) also checks a callback failure on the final midpoint. Pass the original error through. |
| Two labels project to the same second value or times decrease | [Anchors::new](../../crates/orbital_events_access/src/anchors.rs) rejects the input with `OrbitError::InvalidQuery`. [Ephemeris tests](../../crates/orbital_events_access/tests/ephemeris.rs) distinguish a query aliasing a knot, which returns `OrbitError::Resolution(at)`. |
| Sampled access runs out of iterations | Preserve `Error::IterationLimit` and width. [Geometry tests](../../crates/orbital_events_access/tests/geometry.rs) also reject bad anchors. |
| Admitted projected pair has no interior midpoint | Preserve Events `Error::Resolution`, as for failed gap or instant conversion. Add a direct sampled-edge regression before extraction. Admission already succeeded. |
| A supplied residual is NaN | Refuse it at the new interface. Freeze domain validation and failure order before routing either caller through it. |

The last two rows are acceptance cases. Do not infer coverage from tests
of other searches. The [Astro binding](../../packages/orbital_astro/native/numerical/src/lib.rs)
maps contact errors to `not_bracketed`, `root_epoch_resolution_insufficient`
or `root_refinement_not_converged` with `root_iterations` and
`remaining_event_time_bracket_s`. The [Events binding](../../packages/orbital_events/native/access/src/lib.rs)
collapses both admission and solve failures to `None`.
[Elixir Access](../../packages/orbital_events/lib/orbital/events/access.ex)
takes the scalar route on `nil` to recover detector-specific behavior.
Keep these distinct policies and the independent
[Elixir root solver](../../packages/orbital_foundation/lib/orbital/foundation/bracketed_root.ex).

## Conditional delivery — adaptive integration

Reopen extraction when a named Rust caller needs a different state size
(for instance mass or sensitivity columns), J2 or trajectory needs adaptive
integration and would create a cycle, or a non-orbit host caller needs an
explicit adaptive method with dense output. Check the actual method and
error budget then. An analytic example alone does not justify the move.

Today the [ordinary application](../../examples/orbita_consumer/src/main.rs)
uses checked Earth-centred GCRF data and a TAI stop. With its typed inputs,
the shipping call is short.

```rust
let orbit = Orbit::new(model, initial)?;
let end = orbit.propagate(Run(1), stop)?;
end.check(Run(1), &orbit, stop)?;
let gradient = end.force_jacobian()?;
```

[Orbita](../../crates/orbita/src/lib.rs) owns exact subtraction, projection,
model and run identity, input revision and the original stop. It refuses
600 s plus 1 fs when the offset cannot round-trip. The ordinary call needs
no derivative setup. The optional gradient in s⁻² and directional first
and second derivatives reuse the same Grabitate point mass at the accepted
position with fixed gravitational parameter. Reject the singular origin.
A local derivative failure leaves the accepted orbit usable.
[Direct composition](../../examples/orbit_direct_consumer/src/main.rs)
uses `solver_input` and a custom force and returns raw samples.

Keep these boundaries when separating the [cursor](../../crates/orbital_astro_numerical/src/solver.rs)
and [Hairer DOP853 tableau](../../crates/orbital_astro_numerical/src/tableau.rs).

| Kernel responsibility | Adapter responsibility and replay constraint |
| --- | --- |
| First-order derivative on finite `[f64; N]`, positive N, elapsed coordinate from zero plus offset | Astro converts Cartesian km and km/s to six components and supplies velocity in km/s and acceleration in km/s² as the two derivative triples. Preserve internal stage time `(origin + node) + h*c`, endpoint `origin + end` and margin `origin + elapsed`. Regrouping can lose a small increment. |
| Component scales, embedded fifth and third order estimates, startup and step control | Supply absolute tolerances by component and one relative tolerance. Astro defaults to 10⁻⁶ km, 10⁻⁹ km/s and relative 10⁻¹². Scale by absolute tolerance plus relative tolerance times the larger endpoint magnitude. Preserve the adapter's grouped sum of scaled squares `(a²+b²+c²)+(d²+e²+f²)` even at startup. A flat fold can change the last bit and cross the acceptance threshold. Keep both `powf` exponents ±1/8 and their optimization barriers. |
| Pull cursor, step sources, statistics, retry, landing and derivative reuse | Supply sorted interior hard stops and nondecreasing elapsed requests. A partial grid permits overshoot up to the next stop or horizon. Land when `node + 1.01 * proposal >= stop`. Reuse the derivative there. Split and restart at an impulse. Keep force order and the first error. A single force keeps signed zeros. Multiple forces start from the first term unless sharing prepared data, in which case prepare once and sum from positive zero. |
| Trial inspection before acceptance | After error control passes, let the domain request a lazy dense probe and return continue or retry to an interior root. Retry from the old node. Charge 12 stage calls for the shortened-away trial, 11 for an error rejection, three per extension. Keep probe and output extensions separate even if no root survives. |
| Current seventh-order dense polynomial and an accepted-segment sink | The probe uses `(t-start)/h`. Ordinary evaluation uses `(t-start)/(stop-start)`. Rounded widths may differ. The adapter bounds retained steps, packs accepted segments once and controls public coverage. No second history in the kernel. |

Illustrative future calls show the adapter supplying physical policy and
a separate analytic witness with two components.

```rust
let mut arc = Dop853::new(y6, origin, span, settings, stops, |t, y| {
    let [x, y, z, u, v, w] = y;
    let a = force.acceleration(stage(t, [x, y, z], [u, v, w]))?;
    Ok([u, v, w, a[0], a[1], a[2]])
})?;
let state = arc.sample(target, inspect_trial, retain_segment)?;

let mut oscillator = Dop853::new([1., 0.], 0., span, controls, &[],
    |_, [x, v]| Ok::<_, std::convert::Infallible>([v, -x]))?;
let sample = oscillator.sample(t, continue_trial, discard_segment)?;
```

Compare the latter with cosine and negative sine at nodes and interior
times. Preserve invalid input, callback cause, overflow, step underflow,
attempt and retained-step limits and event failures separately. Discard a
failed integration cursor. Callbacks can repeat or go backwards. Charging
a battery inside a derivative call would debit or credit a discarded trial.
Only the owner of an accepted transition applies effects. OTP owns durable
publication, checkpoint identity, retry and resume. Cursor export needs a
separate recovery contract.

### Dense output and interpolation

[History](../../crates/orbital_astro_numerical/src/dense.rs) ends at the
last emitted sample, even when the internal step ran farther. Return that
exact final state. At internal knots the packed search selects the preceding
polynomial. Keep the 400-byte little-endian runtime rows (start, stop, eight
position triples, eight velocity triples) with the adapter and
[DenseEphemeris](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical/dense_ephemeris.ex),
including one-sided jump handling in Elixir. The separate
[packed batch layout](../../packages/orbital_astro/docs/numerical_propagation.md#packed-layout-version-2)
uses 64-byte big-endian state rows. Preserve both.

`EarthView::eme2000` declares Earth-centred axes and a relative clock
with a split zero and scale. It performs no transformation.
[Ephemeris and StateEphemeris](../../crates/orbital_trajectory/src/ephemeris.rs)
own position versus full-state queries, frame, clock and span checks.
Keep [prepared Chebyshev series](../../crates/orbital_astro_ephemeris/src/lib.rs)
with target, observer and TDB coverage. [Trajectory reconstruction](../../crates/orbital_trajectory/src/timeline.rs)
uses projected UTC width for cubic Hermite or a zonal coast. Access
anchors use a split gap for ordinary queries and projected width for
sampled refinement. Their [Hermite weights](../../crates/orbital_events_access/src/lib.rs)
also group terms differently. [Elixir OEM interpolation](../../packages/orbital_orbit_data/lib/orbital/orbit_data/oem_interpolation.ex)
retains source coverage and covariance metadata and refuses extrapolation.
A common polynomial degree does not establish interchangeable clocks,
endpoint ownership or rounding.

## Alternatives and arithmetic

Keeping all methods local has the lowest immediate replay risk. It also
leaves two implementations of the same root iteration to maintain.
Shared arithmetic with domain adapters removes that duplication without
making either caller depend on the other. The split follows
[Orekit's numerical propagator](https://www.orekit.org/site-orekit-latest/apidocs/org/orekit/propagation/numerical/NumericalPropagator.html)
accepting a [Hipparchus integrator](https://www.hipparchus.org/apidocs/org/hipparchus/ode/ODEIntegrator.html)
and [Basilisk's separation of state and integration](https://avslab.github.io/basilisk/Learn/makingModules/advancedTopics/integratorArchitecture.html).
[SciPy events](https://docs.scipy.org/doc/scipy/reference/generated/scipy.integrate.solve_ivp.html)
illustrate the limits of sign-change detection. Nested switches still
need a domain search. [Hairer's reference](https://www.unige.ch/~hairer/software.html)
describes DOP853 and its continuous extension.

The following source review covers host configurations. All four use
`std` in the paths considered. None of the reviewed manifests declares
a minimum Rust version. Edition 2024 alone requires at least Rust 1.85.
Compatibility of each resolved graph with 1.91 and Thumb is unverified.
Costs below are structural. There are no comparable local binary64 timings
for these candidates.

| Candidate and license | Fit, cost and reason to reconsider |
| --- | --- |
| [roots 0.0.8](https://docs.rs/crate/roots/0.0.8/source/Cargo.toml.orig), BSD-2-Clause | No runtime dependencies. [Brent](https://docs.rs/crate/roots/0.0.8/source/src/numerical/brent.rs) uses scalar locals, a convergence policy and `SearchError`. It evaluates endpoints itself, takes a scalar-returning callback and returns a scalar. Consider for a new caller without fallible evaluations or bracket evidence. |
| [ode_solvers 0.6.1](https://docs.rs/crate/ode_solvers/0.6.1/source/Cargo.toml.orig), Apache-2.0 | nalgebra, simba, num-traits, serde and thiserror. [Dop853](https://docs.rs/crate/ode_solvers/0.6.1/source/src/dop853.rs) uses scalar absolute and relative tolerances. [System](https://docs.rs/crate/ode_solvers/0.6.1/source/src/dop_shared.rs) has no derivative error return. Integration errors and vector-backed outputs suit a batch caller that accepts those constraints. |
| [differential-equations 0.7.1](https://docs.rs/crate/differential-equations/0.7.1/source/Cargo.toml.orig), Apache-2.0 | Edition 2024, simba and a derive crate, optional matrix backends. DOP853, [scalar or vector tolerances](https://docs.rs/crate/differential-equations/0.7.1/source/src/tolerance.rs), fallible solves, [vector output](https://docs.rs/crate/differential-equations/0.7.1/source/src/solution.rs) and [Brent–Dekker events](https://docs.rs/crate/differential-equations/0.7.1/source/docs/event-handling.md). Revisit for new dense-output problems with different event semantics. |
| [diffsol 0.21.0](https://docs.rs/crate/diffsol/0.21.0/source/Cargo.toml), MIT | Linear and nonlinear solver packages, nalgebra and faer by default, serde and petgraph among other inputs. [BDF and SDIRK](https://docs.rs/crate/diffsol/0.21.0/source/src/lib.rs) offer absolute and relative controls, `DiffsolError`, matrix workspaces, collected output or stepping, and sensitivity support. Revisit for a stiff thermal system if matrix storage and factorization costs pay off. |

A different root sequence can change reported brackets, counts and
estimates even inside tolerance. A changed controller can alter accepted
counts and packed history. These are compatibility risks inferred from the
interfaces. No substitution was measured. Adoption would require a separate
owner decision, license and transitive review, offline provisioning, audit
changes and evidence on real callers under the [dependency rules](../rust.md#crate-inventory).

Keep the ordinary solver concrete. The [scientific requirements](../rust_foundations.md#scientific-api-requirements),
[backend review](numerics.md) and [arithmetic comparison](experiments/comparison/README.md)
leave room for f32, forward and reverse derivatives, higher precision and
outward-rounded intervals on smooth models. None is promised through this
adaptive loop. A force gradient does not differentiate event time, switches,
resets or clipping. A box containing the singular origin needs refusal or an
inconclusive result. Sampling cannot certify containment.

A portable root implementation could take a reviewed correctly rounded
square root for the interpolation test, as navigation does. The core
operation is experimental on [Rust 1.91](https://github.com/rust-lang/rust/blob/1.91.0/library/core/src/num/f64.rs)
and [1.100](https://github.com/rust-lang/rust/blob/1.100.0/library/core/src/num/f64.rs).
Wait for a portable caller, preserve the simple host call and verify Thumb
before claiming portability. DOP853 also uses [powf](https://doc.rust-lang.org/std/primitive.f64.html#method.powf)
with unspecified precision. A bare `no_std` port cannot assume the host
implementation or replace it with repeated square roots and claim replay.

## Migration and verification order

1. **Freeze both traces first.** Record callback arguments, order, errors,
   endpoint and midpoint hits, counts, final brackets and residuals for
   both sign orders, adjacent floats, iteration exhaustion and nested
   contacts. Compare against the scalar Elixir paths and analytic roots.
   Establish timing, allocations and text size on existing access and
   contact cases before changing either caller.
2. **Move both refinements together.** Foundation owns the common iteration.
   Add the primary to the root workspace, lock, [members](../../crates/members),
   TestPlan edges and external inputs. Update affected binding locks.
   Only Astro contact and Events sampled refinement import `ebazle::roots`.
   Remove the two local iteration loops and their inverse quadratic
   interpolation formulas once the shared implementation passes. Keep domain regression
   tests. Exercise a one-dependency Cargo application offline by path and
   pinned Git on 1.91 and 1.100 without BEAM. Require exact same-build
   traces, unchanged native errors, [contact tests](../../crates/orbital_astro_numerical/tests/arc.rs),
   [Orbita tests](../../crates/orbita/tests/propagation.rs),
   [access](../../examples/access_windows_consumer/) and
   [replay](../../examples/propagation_replay_consumer/) consumers,
   [access windows](../../packages/orbital_events/test/orbital/events/event_detectors/access_windows_test.exs)
   and [target visibility](../../packages/orbital_events/test/orbital/events/event_detectors/target_visibility_test.exs).
   Repeat the same measurements. Revert callers, registration, bindings
   and package together if evidence diverges.
3. **Only on a trigger, move DOP853.** Freeze the six-component path first.
   Move the kernel and current segment into Ebazle, migrate the Astro adapter
   and named caller, then retire the old loop. Preserve state bits, statistics,
   error order and packed rows within a build. Check the oscillator, the
   analytic inclined circle, all affected examples and the
   [scalar integrator](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical/dop853.ex).
   Repeat gravity coast and 600 s Orbita measurements, including zero
   allocations for ordinary propagation, retained storage and code size.
   Revert this move independently, retaining the shared root finder.

For both moves declare cross-profile numerical tolerances in advance and
keep discrete decisions exact. Compare local and worker-loss replay,
serialized recovery and retry using the [ground witnesses](../rust.md#dated-propagation-replay).
[StateArc](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical/state_arc.ex)
selects eligible native batches after preparation. Preserve scalar dispatch
for unsupported inputs and do not retry a failed native propagation as scalar.

**Cost context.** On one M1 Pro the [gravity coast study](../rust.md#gravity-coast-measurements)
reported 0.793 ms native versus 4.668 ms scalar for a day of point-mass
samples and 150,000 binary bytes for 375 retained zonal steps. Local Orbita delivery
measurements at `cbff95bd9` gave ordinary medians of 4.14 and 2.95 µs on one M1 Pro with Rust
1.91 and 1.100 respectively and no allocations in measured calls. The timing log is
outside the repository. These observations differ from the earlier [SDK experiment](sdk.md).
Neither isolates root cost or predicts a speedup.

### Retained owners and deferred moves

- **Astro** keeps `orbital_astro_numerical` as the real Cartesian adapter.
  No import changes for Orbita, [prepared forces](../../crates/orbital_astro_forces/src/lib.rs),
  the numerical binding or external callers. Keep the `Gravity` re-export.
  Removing it would require direct J2 imports and dependency review for
  forces, binding, Orbita tests, the numerical, direct orbit, body gravity,
  maneuver targeting and navigation maneuver consumers, plus the historical
  SDK baseline. Review eventual Orbita-family placement separately.
  Preserve the [J2 RK4 coast](../../crates/orbital_j2/src/lib.rs), including
  position-only work, and Elixir RK4, step doubling, variational and burn
  calculations. A Rust extraction grants no Elixir migration authority.
- **Mission Analysis** keeps [screened electrothermal replay](../../crates/orbital_mission_analysis_electrothermal/src/screened.rs)
  calling the [thermal integrator](../../crates/orbital_mission_analysis_thermal/src/solver.rs)
  with temperatures, duration and heat inputs. Its implicit SDIRK2 uses
  step doubling, a frozen Jacobian and a trial budget. [Thermal crossings](../../crates/orbital_mission_analysis_thermal/src/dense.rs)
  use monotone cubic pieces and 48 bisections. Retain separate battery,
  reflector and trajectory bisections with their domain owners and limits.
- **Attitude** keeps [DOPRI5](../../crates/orbital_attitude_simulation/src/step.rs)
  until quaternion projection and dense behavior are reviewed.
  **Estimation** retains [portable navigation](../../crates/orbital_estimation_navigation/src/kernel.rs)
  with fixed steps, transition rows and reused QR scratch. Neither needs
  host DOP853. No transition-matrix implementation is scheduled here.

These retained paths need no rollback. Carry their ownership and the two
reversible moves into the cross-family review. Follow the
[ground boundaries](boundaries.md) and [current holds](README.md#working-on-ortzi).
GitHub owns scheduling. Ground migration and paused research stay paused.
