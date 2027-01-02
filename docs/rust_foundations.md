# Rust scientific foundations

## Scientific API requirements

New and redesigned engineering APIs must make ordinary calculations easy
and expose advanced numerical analysis through the same physical model.
Review both uses before committing to a public interface.

- **Everyday use.** A downstream Rust caller must be able to construct a
  physical state and propagate it with documented defaults, normally
  `f64`. The caller should need no explicit scalar type, derivative seed,
  backend, allocator or solver internals. Keep units, frame, epoch, model
  assumptions and error handling visible.
- **Physical correctness.** Encode dimensions, distinct physical meanings,
  absolute values versus differences, frame direction and validated
  invariants in types where known. Use compile-fail examples for invalid
  combinations. Check dynamic frames, data provenance, epoch alignment
  and numerical domains at runtime. Preserve these semantics at packed
  boundaries and in derivative outputs.
- **Advanced use.** Let callers choose appropriate arithmetic for the same
  equations. Establish support for single and double precision, automatic
  differentiation through second order, higher precision and validated
  intervals on representative smooth models. Document support and limits
  per model and target. Keep host-only dependencies out of portable builds.
  A discrete planner need not implement scalar differentiation.
- **Evidence.** Compare nominal values and sensitivities to independent
  references. Declare tolerances, precision loss, singularities and the
  treatment of events, saturation and solver branches. Document when a
  derivative is undefined or an enclosure is inconclusive. Measure the
  default path against the current implementation, including allocations
  and binary size where relevant.

For example, use one point-mass acceleration law for an ordinary orbit
propagation and an advanced evaluation of the acceleration Jacobian with
respect to position. The Jacobian has units of inverse seconds squared.
Check it against the analytic gradient at an off-axis position. Reject the
singular origin. A validated interval result needs a containment argument
and outward rounding. Agreement at sampled points alone cannot prove it.

## Foundation decisions for a recorded observation

The review below applies to the existing replay and its published contracts.
Use its evidence when evaluating an interface change. The requirements
above describe how to design and verify new interfaces.


**Retain the current interfaces.** The [recorded observation](../packages/orbital_bench/dev/observation.md)
needs exact decisions about age and coverage. The continuous models need
specific scales, frames and numerical policies. No additional common library
or native entry point is justified by these callers.

| Area and owner | Decision and failure to prevent | Compatibility, rollback and evidence to reopen |
| --- | --- | --- |
| [Time](#time-and-freshness) · Foundation, estimation and bench | Retain split ground epochs and typed estimate metadata. A rounded absolute second can hide an expired sample. | Preserve signed GPS and unsigned scenario words. Revert a candidate encoder to whole-second fixtures if accepted bytes change. Measure conversion and replay for fractional recordings. |
| [Frames and units](#frames-and-units) · Astro, SGP4 and attitude | Retain runtime frames and explicit units. Defer static markers. Rotating velocity as a free vector omits frame motion. | Preserve the packed rotation and reference rows. Reopen for two Rust state consumers with the same convention or a demonstrated mix-up. Compare batch throughput, text size and independent residuals. Fall back to the current prepared transforms. |
| [Matrices](#matrix-work) · Estimation and attitude | Retain local factors and workspaces. Symmetrizing a malformed fix would change rejection. | Keep factor order and gate results. Require matching arithmetic and failure policy in two users. Compare step tails, allocations, scratch and stack, reverting to local kernels on any discrete or replay difference. |
| [Ground](#ground-and-replay) · Foundation, package adapters and studies | Retain direct Elixir operations and coarse native work. A scalar crossing per control tick would multiply dispatch and packing costs. | Preserve public APIs, worker identity checks and artifacts. Reopen only with a measured end-to-end bottleneck. Compare local and two-worker time, bytes and per-process RSS. Restore the complete matched build and compatible checkpoints on regression. |

## What sharing rotations bought

A Cargo caller can depend directly on [portable arithmetic](../crates/orbital_foundation_rotation/src/lib.rs).
The [external hold](../examples/attitude_simulation_consumer/src/main.rs)
uses the same nonidentity rotation in control, wheel dynamics and host
simulation. `Vector3`, raw `Quaternion` and checked `UnitQuaternion` have
distinct roles. [Wheels](../crates/orbital_attitude_wheel_plant/src/plant.rs)
remains an array alias. The [rotation examples and controls](rust_math_conventions.md#compile-time-checks)
reject wheel momenta as a quaternion argument or plant attitude, raw input
as a checked rotation, rotating directly with raw input, reading the private
field and mutating its components. They cannot detect a wrong axis label.

Keep active scalar-first Hamilton order, separate multiply and add, the
double cover and each caller's half-turn rule. Checking preserves bits.
A product needs a fresh check before use as a unit rotation. Keep projection,
square root, sign choice, validation order and error reporting with each
[consumer](rust_math_conventions.md#consumer-map). Retain independent oracles.

The [December 2026 comparison](rust_math_conventions.md#migration-measurements)
on M1 Pro, Rust 1.100.0 release, found that even moving validation out of
line changed the replay loop. All final pairs met cost budgets. Three
[accepted exceptions](rust_math_conventions.md#acceptance-despite-reference-variation)
remain inconclusive. Reference coefficients of variation were 2.676% for
`acquisition_6` and 8.934% for reversal against 2.5%, and 6.856% for W2
coordinator peak RSS against 5%. Keep 1.05× for the probes and 1.10× plus
32 MiB for that coordinator. The earlier W2 series missed one pair.
The [full-history memory question](feature_set/shared_rust_pilot_review.md#open-gates-and-hazards)
is separate. Neither loopback workers nor emulated targets establish
multi-host performance or hardware timing.

## Time and freshness

### One recorded observation

1. The [plan](../packages/orbital_bench/dev/support/observation_plan.ex)
   converts 820929600 UTC seconds from noon 2000-01-01 to 820929618 GPS
   seconds from noon on that date **in GPS**. It converts window endpoints
   before subtracting. Scenario zero is 820929618000000000 GPS ns.
   The [tape](../packages/orbital_bench/native/observation/src/tape.rs)
   reads little-endian words, interpreting the GPS bits as signed.
2. The [recorder](../packages/orbital_bench/native/observation/src/record.rs)
   supplies a noisy prior and six fixes in Earth inertial J2000 axes,
   position in km then velocity in km/s. The [walk](../packages/orbital_bench/native/observation/src/lib.rs)
   checks GPS origin plus unsigned elapsed ns for overflow. Initialize at
   zero, then step [navigation](../crates/orbital_estimation_navigation/src/lib.rs)
   every 60 s even without a fix. Duplicate, backward and off-grid steps
   fail before advancing. A late or rejected fix can leave a valid prediction.
   Expiry is the last accepted epoch plus 300 s, saturating at signed maximum.
   The sample advances independently. Step before a query at a correction.
3. Map the committed [tag](../crates/orbital_foundation_estimate_tag/src/lib.rs)
   through `ScenarioEpoch`. A present time before origin fails. Missing
   maps to zero placeholders. Age is unavailable for missing or future
   samples and can exist for invalid ones. Coverage requires valid quality
   and includes both ends. `Gps(i64)` and `Scenario(u64)` prevent cross-basis
   comparisons. Two scenarios with different origins still share one type.
4. Every second the recorded attitude stand-in must be sampled now. It
   carries 50 µdeg knowledge uncertainty and validity through now + 1000 ns.
   Wheel feedback can be two seconds old inclusive. The [controller](../packages/orbital_attitude/docs/tick_contract.md)
   receives binary64 elapsed and hold durations in seconds. The terminal
   sample at 370 s issues no new hold. Plant truth stays with recording and
   scoring. Orbit estimates supply no attitude knowledge.
5. At 300 s an immediate ten-second collection would precede the window,
   so the shadow reply is defer. At 360 s
   the nominal reply recommends execution for a ten-second collection
   within the 360–390 s window. In `exact` only the 60 s fix arrives,
   so coverage ends at 360 s inclusive. In `lapse` the upper clock bound
   increases by **one integer nanosecond**. This deliberate edit makes
   conditions unknown and inhibits execution. With no fixes, 300 s is
   still covered and the next minute expires. [Shadow](../packages/orbital_resources/docs/shadow_decision_contract.md)
   uses unsigned scenario words. The walk checks both clock endpoints and
   caps conditions validity at orbit expiry. No reply commands the plant
   or changes a reservation.

### Where precision changes

[Epoch](../packages/orbital_foundation/lib/orbital/foundation/epoch.ex)
stores floor seconds and a nonnegative integer fraction below 10¹⁵ fs in
the declared scale. Use integer parts for exact decimals. Float input
has already rounded. Subtract parts before projecting a duration with
`diff/2`. A scale label alone never converts an instant.

* On the GPS scale the exact word is `s × 10⁹ + fs / 10⁶` only for zero
  remainder and a signed 64-bit result. Invert with floor division and
  nonnegative modulus by 10⁹, multiplying the remainder by 10⁶.
  Thus −1 ns is (−1, 999999999000000). The [boundary test](../packages/orbital_bench/test/observation_epoch_test.exs)
  includes both limits, overflow and ±1 fs. This is a representability
  check. Both the plan and [navigation packing](../packages/orbital_bench/dev/navigation_host.exs)
  currently match only whole GPS seconds. A truncated [GNSS week](../packages/orbital_foundation/test/orbital/foundation/gnss_time_test.exs)
  needs a reference epoch to resolve rollover.
* Calendar UTC counts 86400 labels per day. Use [Utc](../packages/orbital_foundation/test/orbital/foundation/utc_test.exs)
  for 23:59:60, reject unannounced insertions and deleted labels, and convert
  both endpoints to TAI for SI duration. Across the 2016 insertion,
  23:59:59 to midnight spans two SI seconds. Bind the [leap publication](../packages/orbital_foundation/lib/orbital/foundation/leap_seconds.ex)
  and supply DUT1 for UT1 conversion. Check [scale boundaries](../packages/orbital_foundation/test/orbital/foundation/epoch_test.exs)
  and [independent precision vectors](../packages/orbital_foundation/test/orbital/foundation/precision_test.exs).
  The [SOFA time cookbook](https://www.iausofa.org/cookbooks) explains
  UTC quasi-Julian dates. Do not treat these as uniform elapsed days.
* Separate host paths use binary64 seconds. [Dynamics](../packages/orbital_attitude/lib/orbital/attitude/dynamics.ex)
  requires one continuous scale and rejects a UTC leap crossing before
  packing via [continuous_span](../packages/orbital_astro/lib/orbital/astro/environment/ephemeris_time.ex).
  The [leap case](../packages/orbital_attitude/test/fixtures/dynamics_baseline/leap.json)
  covers 536500799 UTC + 2 s. This guard is specific to UTC.
  [Trajectory](../packages/orbital_astro/lib/orbital/astro/trajectory.ex)
  uses absolute UTC seconds from noon 2000. Its [timeline](../crates/orbital_trajectory/src/timeline.rs)
  subtracts anchor times for reconstruction, checks increasing bounded
  gaps and borrows Sun and orientation rows. The checked Rust constructors
  require finite, strictly increasing UTC seconds for Sun and anchor rows.
  Daily rows must increase both in UTC and after adding each TAI−UTC offset
  in binary64. Equal projected keys cannot define an interpolation interval.
  CIP and correction components may repeat or decrease on their implicit
  grids. Leap publications instead use descending integer UTC and TAI
  starts. Keep both keys and the selected offset, and hand unrepresentable
  civil instants back to the scalar resolver. [Orientation](../crates/orbital_orientation/src/lib.rs)
  applies the daily TAI−UTC offset and 32.184 s for TT, using UT1−UTC
  for Earth rotation. At 800000000 s adjacent floats differ by 2⁻²³ s
  (119.21 ns). The adjacent ERA test distinguishes them. This grid cannot
  decide nanosecond freshness.
  The [orbit clock](rust.md#orbit-queries) preserves original split queries,
  refuses loss of split precision and distinguishes local coordinates from
  dated offsets. Access retains original labels at exact projected knots.
* The alternative [attitude estimator](../crates/orbital_attitude_control/src/estimator.rs)
  uses unsigned scenario ns, one-second ticks and half-step gyro samples.
  Arrival, sample time and latency remain separate. An invalid gyro sequence
  breaks propagation. This estimator and the host models above are separate
  from the nominal recording.

### SGP4 has two time paths

[Initialization](../packages/orbital_sgp4/lib/orbital/sgp4.ex) and the
[native catalog](../packages/orbital_sgp4/native/sgp4/src/lib.rs) project
split UTC to binary64 seconds, floor whole days, divide the residual by
86400 and evaluate `2451545.0 + whole + fraction - 2433281.5` in order.
Keep this order for [sidereal and deep-space terms](../crates/orbital_sgp4_model/src/vallado.rs).
Around JD 2451545 the spacing is 2⁻³¹ days, about 40.233135 µs.

The [fixture check](../packages/orbital_sgp4/test/epoch_precision_test.exs)
compares the exact rational value of the returned days with integer
femtoseconds, rounding the final absolute error to picoseconds. All 33
eight-digit TLE day fractions decode exactly (864 µs per digit increment).
Maximum initialization error was **19.783630 µs**. The OMM fraction
0.123456 s has 1 µs resolution and gave **6.080956 µs** error. These
are fixture results. They give no general orbit error bound.

For queries retain the original split epoch. Subtract UTC seconds and
fractions, borrow across the second in either direction, then project
and divide by 60. These are calendar minutes. The native grid saturates
whole-second subtraction and rejects fractions outside [0, 10¹⁵).
The [API](../packages/orbital_sgp4/test/api_test.exs) limits offsets to
±2000000 minutes. At 820929600 UTC, ±0.5 ns around the boundary project
to the same absolute float. The batch still matches propagation at the
independently specified ±1 ns differences and differs from zero offset.
Conversion to floating minutes can still round. Keep [catalog parity](../packages/orbital_sgp4/test/catalog_test.exs)
and the Python OMM state comparison as separate checks.

**Remaining time gaps.** Neither whole-second loader exercises fractional
GPS packing end to end. The test supplies no production converter. Keep
nanosecond decisions off absolute floating grids. The SGP4 measurements
cover only the cited inputs.

## Frames and units

Consider a related ground caller, a TEME state from SGP4 requested in
ITRF or GCRF. The [batch](../packages/orbital_sgp4/lib/orbital/sgp4/batch.ex)
prepares a transform for each query epoch and policy. For a changed frame,
it writes three matrix rows followed by angular velocity in destination
axes, twelve native-endian binary64 values (96 bytes). Matching frames
use an empty rotation block. The [adapter](../packages/orbital_sgp4/native/sgp4/src/lib.rs)
indexes the same rotation for every object at that epoch. As in
[Prepared.rotate](../packages/orbital_astro/lib/orbital/astro/frame_transform/prepared.ex),
for these coincident origins compute

```text
r' = M r                       km
v' = M v − ω × r'              km/s
Ṁ Mᵀ = −[ω]×                   ω in rad/s
```

The [host kinematic transform](rust.md#earth-state-preparation) carries
angular velocity in target axes. Daily rate stencils prefer the following
permitted interval and then the preceding one, preserving the published
node value. A stationary source vector can have nonzero destination velocity.
[NAIF's frame treatment](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/req/frames.html)
also distinguishes position and state transformations. Keep multiply
and cross products separate from the host choice of axes, epoch, Earth
orientation parameters (EOP), celestial intermediate pole (CIP) coverage,
leap publication and interpolation policy.

* The [independent PyERFA states](../packages/orbital_sgp4/test/api_test.exs)
  check both destinations to 2×10⁻⁸ km and 2×10⁻⁹ km/s per component.
  The reversed grid compares two paths through the same implementation.
* The [SOFA and corrected CIO examples](../packages/orbital_astro/test/orbital/astro/earth_orientation_test.exs)
  check Earth orientation. The [Richardson test](../packages/orbital_astro/test/orbital/astro/earth_orientation_rates_test.exs)
  differentiates GCRF→ITRF position rotations at 300 and 600 s offsets,
  independently checking the rate formula with the same model. The TEME
  edge freezes the poles and uses corrected spin. Do not transfer the
  full CIO derivative to that edge.

In the [attitude sample](../packages/orbital_attitude/docs/tick_contract.md),
an active quaternion maps body to inertial axes. The measured body rate
is in body axes in rad/s. The fixed recorded demand uses identity and
zero derivatives. Reference rows carry spatial rate and acceleration
in inertial axes, rad/s and rad/s². The ground dynamics adapter converts
initial spatial degrees/s to radians/s and rotates by the inverse attitude.
At identity the spatial and body components coincide, which can hide a
missing inverse rotation. The degrees-to-radians scale still applies.

A typed transform with source and destination parameters could reject a
GCRF state passed to a TEME input or a reversed composition. Distinct
position, velocity, body rate and spatial rate types could reject using
a free-vector operation on a state or passing degrees/s as radians/s
if units are also encoded. A bare `Vector3` permits those substitutions.
The [planned slew](../crates/orbital_attitude_slew/src/motion.rs) now uses
distinct degree derivative types. Its `reference_at` returns the portable
rotation reference with distinct radian types. Control retains raw validation.
Even typed arguments cannot prove correct labels, grid ordering, epoch
alignment, table currency or consistency of ω with M. Preserve runtime
[Frame](../packages/orbital_foundation/lib/orbital/foundation/frame.ex)
checks, unit suffixes and independent state evidence.

**Remaining frame gaps.** The SGP4 grid pairs epochs and rotations by
index alone. Neither the binary layout nor `Vector3` detects a swapped
row or wrong units. The TEME spin assertion and state comparisons leave
the frozen-pole edge without the independent derivative check used for CIO.

## Matrix work

| Property | [Navigation](../crates/orbital_estimation_navigation/src/kernel.rs) | [Multiplicative attitude filter](../crates/orbital_attitude_control/src/estimator/math.rs) |
| --- | --- | --- |
| Stored state | Lower L of P = LLᵀ, 21 doubles at `i(i+1)/2+j` for j ≤ i. Rows have position or velocity units. | Dense row arrays, 36 doubles for attitude error and gyro bias covariance. Units are products of the two axes. |
| Prediction and update | Apply right Householder reflectors to six active rows of width 12, then a 12×12 joint correction. Scale by row maximum, accumulate squares in order, choose the sign to avoid cancellation and restore positive diagonals. | Propagate dense products. Factor the 3×3 innovation and reuse three reciprocal diagonals for the residual and six gain solves. Fold reset into both Joseph factors, add measurement noise, then average mirrored entries. |
| Failure policy | Reject unequal mirrored entries of input fix covariance and nonpositive Cholesky pivots. Reject zero or nonfinite reflector scales. Preserve the innovation gate including equality. | Preserve the innovation test before injection. Check the 6×6 factor before publishing a healthy tick. A bad pivot causes numerical failure. Averaging internal roundoff does not validate external covariance. |
| Storage | Caller scratch holds 6×7 flow and 12×12 work reused across integration and reduction. [Correlated navigation](../crates/orbital_estimation_navigation/src/correlated.rs) adds an 18×18 buffer, also used for 12×24 prediction. | Fixed temporaries and [three state slots](../crates/orbital_attitude_control/src/estimator.rs) for delayed replay. Measure actual stack separately from stored arrays. |

Both portable paths avoid heap allocation. Retain the [resource probe](../crates/orbital_estimation_navigation/tests/resources.rs)
and [estimator walk checks](../packages/orbital_bench/dev/estimator_observation.md).
Changing reduction order may change a threshold decision even when a
residual is small. Keep [dense expansion and Orekit references](../crates/orbital_estimation_navigation/src/references.rs),
the [dense scalar Joseph comparison through a gap](../crates/orbital_estimation_navigation/src/correlated/tests.rs)
and [independent LDLᵀ whitening](../crates/orbital_attitude_control/tests/closed_loop/sim/determination/consistency.rs).
Whitening checks error consistency under the study assumptions. It cannot
establish sensor performance.

Even the similar 3×3 adjugates have different jobs. [Allocation](../crates/orbital_attitude_vehicle/src/lib.rs)
conditions a wheel Gram matrix while [simulation](../crates/orbital_attitude_simulation/src/plan.rs)
checks a finite inverse inertia. The [host harness](../packages/orbital_bench/native/observation/src/tape.rs)
implements both square-root traits with the same host operation. That
saves only a forwarding method if shared. Reconsider when two portable
callers need the same backend contract, including exceptional results.

**Remaining matrix gaps.** Array dimensions give no bound on the linked
stack of a combined walk. The two square-root traits specify no shared
policy for exceptional results. Measure stack and test failure paths
with the intended math backend before sharing an implementation.

## Ground and replay

Keep [Epoch](../packages/orbital_foundation/lib/orbital/foundation/epoch.ex),
[Units](../packages/orbital_foundation/lib/orbital/foundation/units.ex),
[Vector3](../packages/orbital_foundation/lib/orbital/foundation/vector3.ex),
[Quaternion](../packages/orbital_foundation/lib/orbital/foundation/quaternion.ex)
and frame preparation directly usable from Elixir. Quaternion construction
bounds components at ±10¹⁵, rejects norms below 10⁻¹² and normalizes,
including after multiplication. Substituting the raw Rust product would
change results. Add no direct native arithmetic or filter-step API.

* Keep a whole [attitude propagation](../packages/orbital_attitude/native/dynamics/src/lib.rs)
  on a dirty CPU scheduler, SGP4 model grids with six little-endian
  doubles and a separate status byte per sample, and [trajectory work](../packages/orbital_astro/native/trajectory_nif/src/lib.rs)
  on borrowed, VM-local inputs. Keep the [orientation adapter](../packages/orbital_astro/native/earth_orientation/src/lib.rs)
  batch route. Scalar polar, celestial and [composition calls](../packages/orbital_astro/lib/orbital/astro/earth_orientation.ex)
  can recur per prepared epoch. Reuse preparations across objects.
  No measurement here establishes that scalar dispatch dominates.
* Follow the [build rules](rust.md). Mix builds package-local Rustler
  adapters on demand. Keep orientation and SGP4 at Rust 1.86 and the
  portable libraries, trajectory and host simulator at 1.91. Portable
  libraries remain allocation-free `no_std` with no host edges.
* [Elixir/OTP](feature_set/shared_rust_and_flight.md#distributed-execution-contract)
  owns partitioning, supervision, retries, worker compatibility, artifact
  identity and [resume limits](../packages/orbital_studies/lib/orbital/studies/runner.ex).
  Keep exact scientific replay within a build. Declared cross-profile
  tolerances retain exact discrete outcomes and never permit mixed workers.
  The [bench Port replay](../packages/orbital_bench/dev/observation.md)
  compares executable and tape digests and adapter and runner identities.
  Keep placement, timing and memory outside scientific records. This
  development harness and isolated target probes confer no flight authority.

**Remaining ground gaps.** W2 coordinator RSS remains inconclusive and
full-history per-process memory remains open. This review isolates no
scalar orientation dispatch cost. The replay evidence cannot establish
multi-host scaling or hardware timing.

## Implementation order

The [architecture tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Ortzi+%E2%80%94+Product+architecture+and+scientific+foundations%22)
covers the current design studies. The [migration tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22) preserves the implementation
backlog. Observation research remains paused. Its prerequisites include a usable moving
tracking bound and an independent test of attitude knowledge through motion. Both must pass at matching levels
before the [combined host experiment](feature_set/shared_rust_gnc_integration_review.md#combined-replay).
Keep supplied estimates and references in the baseline. Neither proposal
below blocks the two studies.

1. **Bench** should check GPS packing at both fixture boundaries when
   fractional measurements or range risk arrive. Reject sub-ns residues
   and signed overflow before writing. Preserve all whole-second bytes.
   Exercise the limits above, measure packing cost and compare tapes and
   decisions exactly. Promote only if production callers need that policy.
2. **Estimation** should consider `Gps` consistently for prior, last accepted
   time, fix, step, kinematics and correlated inputs if another caller or
   an actual signed-duration mix-up warrants a source change. Raw `i64`
   already rejects `Scenario` and `u64`. A wrapper cannot prove the origin
   or freshness. Keep signed wire words, test misuse with compiling twins,
   and revert the API and callers together if the change fails the
   [migration gates](rust_math_conventions.md#migration-gates-and-rollback).
   Compare matched navigation steps, observation and nadir walks, layout,
   allocation, Thumb text and stack, byte replay and affected ground workloads.
3. Defer broader time, frame, unit and matrix interfaces until the evidence
   in the table exists. Keep environment conversion on the host.

## Reproduce

From the repository root with locked dependencies available, run serially.
The precision, replay and orientation checks below passed on the reviewed
checkout. Ordinary runs exclude tagged integration trials and ignored probes.
The historical rotation budgets were not remeasured.

```sh
tools/test --jobs 1 --only-changed orbital_sgp4 -- test/epoch_precision_test.exs test/api_test.exs test/catalog_test.exs
tools/test --jobs 1 --only-changed orbital_bench -- test/observation_epoch_test.exs test/observation_replay_test.exs
tools/test --jobs 1 --only-changed orbital_foundation -- test/orbital/foundation/{epoch,precision,utc,gnss_time}_test.exs
tools/test --jobs 1 --only-changed orbital_astro -- test/orbital/astro/{earth_orientation,earth_orientation_rates}_test.exs
tools/test --jobs 1 --only-changed orbital_attitude -- test/dynamics_baseline_test.exs
cargo test --locked --offline -p orbital_foundation_estimate_tag -p orbital_estimation_navigation -p orbital_attitude_control -p orbital_bench_observation -p orbital_orientation -p orbital_trajectory --lib
cargo test --locked --offline -p orbital_bench_observation --bin observation_record
tools/test --jobs 1
tools/gate --affected
```
