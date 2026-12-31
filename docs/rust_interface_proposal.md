# Proposed Rust interfaces for orbit access and attitude simulation

**Design reviewed and accepted for staged implementation.** The interfaces below
describe planned changes. Each change still requires the evidence listed here.
The design grants no study or operational authority. Recheck the
[caller map](rust_interface_callers.md) before each change and migrate each boundary with
its callers, without shims. The [foundation](rust_foundations.md),
[rotation](rust_math_conventions.md) and
[ground](feature_set/shared_rust_and_flight.md) decisions remain in force.

## A slew reference that control can consume

**Implemented.** [Slew](../crates/orbital_attitude_slew/src/motion.rs) returns
a checked `DegreeSample` from `Transition::at_epoch`. Its `DegPerSec` and
`DegPerSec2` vectors cannot enter control directly. Field names alone allowed
the same vector to mean degrees or radians.

`Transition::reference_at` calls that lookup once, preserves the quaternion
and multiplies each derivative component by π/180 once. It returns the
[portable rotation](../crates/orbital_foundation_rotation/src/lib.rs) type
`Reference` with raw `attitude`, `rate_inertial_rad_s: RadPerSec` and
`acceleration_inertial_rad_s2: RadPerSec2`. All four transparent wrappers
have private storage, an explicit `new` constructor and a `vector()` accessor.
The command clock still clamps and selects the right side of joins. The
active scalar-first Hamilton rotation maps body to inertial. Double cover,
half-turn choices and spatial derivative axes stay unchanged.

[Control](../crates/orbital_attitude_control/src/lib.rs) decodes ten radian-row
words with `decode_reference` and checks the raw attitude, rate and acceleration
in order at preparation. Estimate rates remain in body axes. The
[external example](../examples/attitude_slew_consumer/src/main.rs)
passes a moving reference directly to a positive hold.

## Orbit query and coverage

**Implementation status** The [host capabilities](rust.md#orbit-queries)
are implemented for Source, ReferenceArc and Events Anchors. The table
below records the design baseline. The host APIs now accept typed samples,
leaps, arc members, disk radii, orientation modes and integration controls.
Host queries distinguish coverage, range and budget failures. Adapters
own the wire layouts. The [SGP4 wrapper and GCRF view](../crates/orbital_sgp4_ephemeris/src/lib.rs) implement both capabilities.

**Design baseline**
The callers in the [orbit map](rust_interface_callers.md#orbit-and-access)
use separate clocks, interpolants and products.

**Proposed**
Host `orbital_trajectory` owns the traits and metadata. Reuse the
existing dependency on `orbital_orientation` for `Instant` and `Scale`. Positions
are geocentric km and velocities km/s in the reported axes. Signatures below omit
visibility and lifetimes.

```rust
trait Ephemeris {
    fn domain(&self) -> Domain;
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError>;
}
trait StateEphemeris: Ephemeris {
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError>;
}
struct Domain { frame: Frame, clock: Clock, span: Span }
struct Epoch { coordinate_s: f64, instant: Option<Instant> }
struct Span { start: Epoch, end: Epoch, include_start: bool, include_end: bool }
struct Position { epoch: Epoch, position_km: [f64; 3] }
struct State { position: Position, velocity_km_s: [f64; 3] }
```

Require `StateEphemeris` for velocity. No zeros, differences or extrapolation to
fill missing data. Bind geocentric frame (EME2000, GCRF or TEME), clock, scale and
endpoint inclusions once before projection. Zero is noon 2000-01-01 in the named
scale. Relative seconds need a named zero tied to a split date for physical
rotation. Unbound local seconds require matching synthetic rotation. Preserve both
the polynomial's binary64 coordinate and the effective dated instant (floor seconds,
0 ≤ fs < 10¹⁵). Checked constructors bind either the original split input (mandatory
for SGP4) or native coordinate. Preserve the former through offset calculation.
Subtract split parts with borrow before projecting durations. Reject collapsed grid
points. Never decide freshness on a float grid.

| Provider and owner | Domain and unchanged arithmetic |
| --- | --- |
| trajectory · Source | Earth J2000 (EME2000), absolute UTC binary64, closed anchor span. Today position only. Retain preceding anchor, bounded gaps, cubic order and zonal J2 position shortcut (h ≤ 10⁻¹² s returns input, otherwise RK4 `step::<false>`). |
| trajectory · ReferenceArc | Declared inertial frame and relative clock. Require at least two knots. For current cadence use x = (t + delay)/10 in [0,n−1). Retain phase, cubic and analytic derivative, then Z rotation of both. Full state. Recheck x even at rounded bounds. Retain both 10 s factors and 0.6 derivative coefficient until the separate cadence change. |
| events_access · Anchors | EME2000 or GCRF, closed first through last. Keep split knots, strictly increasing projections, exact knot epoch and position on a projected hit. Otherwise preserve split gap, projected offset and ordered four-term Hermite sum. Today position only. |
| sgp4_ephemeris · Sgp4 | Split UTC, explicit closed validity within ±2,000,000 calendar minutes of element epoch. Preserve initialization Julian-date order. Subtract split UTC before dividing by 60 for propagation. Full TEME state or transformed GCRF view. |

Propose both capabilities for all four providers. Add finite full states to Source
and Anchors with exact knot velocities, analytic derivatives of their respective
cubics and, for zonal interiors, one full RK4 step (`step::<true>`, same tiny-step
return of the input pair). Require identical position bits on both paths. Position
queries require no new velocity work or frame rates. Independent position-only
providers remain valid.

`Source::state` currently returns inertial position and a 128-byte report (fixed
position, fixed Sun direction, time and nine matrix entries, big-endian). Rename it
`ground_report`. Move packing to adapters with the typed layout change. Sun
interpolation stays linear with existing double normalization. Position alone
requires neither Sun nor EOP coverage.

`OrbitError` distinguishes invalid input, span, gap, stencil, propagation (with
code), resolution and numerical range. Only transformed views and access can return
`Frame(OrientationError)` for frame, clock or scale mismatch, leap, EOP or CIP
coverage, predicted data refusal or missing rates. Include the failing epoch.
Preserve separate search budget and iteration errors. Validate ordered Sun and
anchor times, daily UTC and TAI keys and implicit CIP and correction grids once.
Measure any trusted packed fast path.

Bind leap publication and EOP policy. UTC counts 86400 labels/day. Preserve calendar
searches across offset changes. Reject deleted labels. For unrepresentable
insertions, historical conversions or fixed UT1−TAI outside packed support, retain
ground scalar fallback or report unsupported coverage. Direct TAI daily lookup need
not form a UTC label. Convert both endpoints to TAI for SI duration.

## Generic station search

**Implementation status** [Access](../crates/orbital_events_access/src/lib.rs)
borrows the ephemeris. The anchor-only `ground_grid` preserves the small-time
round trip. The [example](../examples/access_windows_consumer/README.md) shares
one Earth publication between `Sgp4::gcrf` and site rotation. Daily rates are
available through the terrestrial state implementation. The design below
records the original sequencing.
Neither [search](../packages/orbital_events/README.md) finds every pass.

**Proposed**
Use `Access::new(&E, Orientation) -> Result<Access<E>, Error>` for
`E: Ephemeris`. Bind an explicit finite closed interval inside coverage without
shifting an excluded stop. Keep `look(site,t)`, `grid(interval,controls)` and
`Grid::ground_search(site)` generic. Return a `GridReport` for a query scan. Only
the anchor ground grid round-trips |t| < 8 s through split time. Interior anchor look
uses original t for the polynomial and `instant(t)` for orientation. Preserve
per-site budgets, lazy midpoints, issue order and scalar retry. Propagate interior
failures even between valid endpoints. Never return an empty success on failure. A
span can have holes.

Restrict `sample_windows(site,refinement)` to `Access<Anchors>` with segment access.
Keep projected width for Hermite weights. Bisection shifts the original split knot
by fraction × split duration. Chandrupatla uses `instant(trial)` on absolute trials.
Linear skips refinement. Keep `SampleWindows` brackets, fractions, counts and last
midpoint. Bounds concern only refined roots on the interpolant. Linear interpolation
gives an estimate.

Constant rotation retains its declared angle at zero and input coordinate. Its
placeholder scale code does not imply UTC. Keep adapter TDB code 3. Physical
rotation uses split UTC, TAI, TT or TDB via the existing resolver, fixed or daily
EOP, node versus interval prediction flags, TAI interpolation with per-field cubic
flags and linear edges, TT corrections and CIP coverage. Keep Source's separate UTC
table path. Never substitute constant rotation on failure. Apply celestial then
polar factors in order, in reverse order for the inverse, with EME2000 bias only
where due.

Add events_access → trajectory beside orientation. New host `orbital_sgp4_ephemeris`
(SGP4 package) → sgp4_model, trajectory and orientation. Implement the traits on its
local wrapper, never on a foreign model there. Events and SGP4 meet in the
application. SGP4 reaches Astro via orbit_data. Keep the dependency-free model and
its 1.86 consumer intact.

`Sgp4::new(elements, split_utc, gravity, mode, span) -> Result<Self, Error>` binds
model and epoch together. Retain both SGP4 notices. Derive epoch days from that
instant using the [two rounding paths](rust_foundations.md#sgp4-has-two-time-paths).
Epoch status alone does not invalidate later queries.

For `Sgp4::gcrf(&self, orientation) -> Result<Gcrf, OrbitError>`, implement TEME →
ITRF → GCRF using reusable `orbital_orientation` kernels (Rust 1.86). The 1.91
wrapper binds data and composes them. Start with fixed EOP and a checked continuous
provider of dated CIP X, Y, s and their rates at every trial, including off-grid
roots. Use caller-supplied dated values, rates and length of day (LOD). Require matching policy and epoch. Use
[Vallado](https://celestrak.org/publications/AIAA/2006-6753/) UT1 GMST82, zero s′,
frozen poles and LOD-corrected spin on the TEME edge. Invert the full CIO motion
including pole, correction, spin and s′ rates on the other. Reject missing rates for
state. Defer series kinematics until UT1−TAI slope and corrections are available.
With destination angular velocity in rad/s use r′ = M r and v′ = M v − ω × r′ in
existing operation order. Reject raw TEME at station lookup. Keep the independent
ground transform.

## External torque at a solver stage

**Today**
`orbital_attitude_simulation/src/forces.rs` reads three model flags.
`simulation.rs` selects a separate unforced path.

**Proposed**
Keep the host dependencies and use static dispatch throughout.

```rust
trait TorqueModel {
    fn torque(&self, stage: Stage) -> Result<Loads, Error>;
}
struct Loads { body_nm: Vector3, components: Option<[Vector3; 4]> }
// On an immutable Plan, with fresh measured-loop state
fn simulate_measured<T: TorqueModel, S: Sensors, C: Controller>(
    &self, model: &T, sensors: S, controller: C, sink: impl Sink
) -> Result<Outcome, Error>
```

Validate requirements at preparation. Replace `Rows::Packed` with typed
`RowSource<const N: usize>` (length and checked row by index). The dynamics
adapter's `PackedRows` reads unaligned native 10- and 11-word rows on demand.

Stage supplies elapsed seconds, projected body-to-inertial attitude, body rate in
rad/s and optional forcing. Bind inertia, plates and constants to the built-in model. Calls
must be deterministic and side-effect free for accepted, repeated, backward,
rejected and diagnostic-only evaluations. No hidden clock, stream advance, sensor draw or
controller update. Keep existing stage normalization and output rotation distinct. Preserve raw
quaternion derivatives and first errors without another stage unit check. Reserve
static `NoLoad` for proven zero forcing. Built-in components remain gravity
gradient, drag, SRP and bias, summed (g+d)+(s+b). Pass `Environment` inputs
`spin_rad_s` (WGS 84, 7.292115×10⁻⁵), `solar_radius_km` (695700) and `flux_w_m2`
(1361 at 1 au, IAU 2015 B3). Keep 149597870.7 km/au (IAU 2012 B2), exact 299792458
m/s light speed, wind conversion and plate order. Validate finite constants,
positive radii and physical ranges. Check finite loads before use, integrate
inertial impulse from the same total. Keep the four built-in ground channels. Custom
diagnostics carry total body torque with optional components.

Keep `Orbit` as a separate forcing tape on a continuous run clock. Reject UTC leap
crossings at packing. Keep zero through exact duration, short last interval, Hermite
position and derivative, linear Sun position (km) and linear log density (kg/m³
before log). Require coverage for enabled effects.

## One controller call per accepted tick

**Today**
Simulation's `control.rs` uses true wheel feedback and feeds predictions
into dynamics. `simulation.rs` calls `ideal_knowledge` even for open-loop
validation.

**Proposed**
Keep passive, open loop and ideal built-ins on a separate
`Plan::simulate<T: TorqueModel>(&self, model: &T, sink: impl Sink) ->
Result<Outcome, Error>`. Only the measured path accepts a custom controller. Bind
its sensor, estimator and policy afresh for each run.

```rust
trait Sensors {
    fn sample(&mut self, at_ns: u64, truth: SensorSample<'_>) -> Result<Messages, Error>;
}
trait Controller {
    fn tick(&mut self, input: Tick<'_>, request_nm: &mut [f64])
        -> Result<Decision, Error>;
}
```

Passive skips ticks. Tick contains time, elapsed and next hold seconds, optional
typed reference, timestamped estimate and measured wheel feedback with quality and
age. A simulator-owned sensor stage samples truth into dated gyro, camera and wheel
messages. Only messages reach the measured driver’s estimator. Retain packets
for replay. Keep elapsed and hold durations separate from sample timestamps.

Only `IdealTracking` can call `ideal_knowledge` and supply exact wheel data. Use a
private ideal driver outside the public Controller interface. No plant, run, applied
history, forcing or diagnostic handle at initialization or in Tick. Caller-shared
side channels defeat this isolation. Use static dispatch and preallocated scratch and check the entire
request length and finiteness before publication.

The caller stages provisional sink events and commits only on success. External effects cannot be undone. Suppress
commands on invalid, stale or missing required measurements (explicit zero request
and status). Resume only on fresh valid inputs and reacquired estimate. Preserve the
last partial hold. Terminal zero hold observes only, retaining prior command and
clips.

For the measured example validate a whole-second grid. Drive
`estimator::Filter::tick` by integer scenario ns at zero and each second, regardless
of output stride or diagnostics. Supply endpoint gyro at zero, then midpoint and
endpoint gyro, dated tracker and wheel messages. Sample each midpoint once via
`Step::sample` in the accepted-step hook without splitting integration. Never draw
on rejection. Check sample and arrival times, latency, duplicates, order and expiry.
Keep existing grids for the built-ins.

Advance and clamp true rotor momenta from previous applied torques. Compute true
stored momentum in wheel order. Prediction uses telemetry only. The controller
submits requested rotor torques. Before each positive measured hold the plant
independently applies the existing rating, curve and momentum limits using true h
and hold time. Only actual reaction (negative axis sum), actual stored momentum and
applied torques drive dynamics, clipping statistics and conservation. Keep
predictions separate. Reuse the ordered portable limiter without double limiting. Report achieved torques and plant clips separately.
Ideal and open-loop use their original single limiting pass.

Open loop reads the prescribed commands only. Split the portable preflight into
common shape and interval checks, attitude and rate checks, then demand and feedback
checks. Run the middle checks privately on the plant for open loop, including
terminal, preserving first failure without supplying a truth estimate or a dummy
value to a controller.

## One vehicle description, separate policies and state

**Implemented** The [portable vehicle](../crates/orbital_attitude_vehicle/src/lib.rs)
depends only on rotation. Control, agility, envelope, slew and simulation borrow
the same hardware and prepare their own representations. Control uses the separate
four-rotor plant only in tests. The [external example](../examples/attitude_slew_consumer/README.md)
plans, tracks and simulates a pyramid.

```rust
struct Vehicle<'a> { inertia_kg_m2: [[f64; 3]; 3], wheels: &'a [Wheel<'a>] }
struct Wheel<'a> {
    axis_body: Vector3, capacity_nms: f64, rated_nm: f64,
    rotor_kg_m2: f64, curve: &'a [(f64, f64)]
}
struct Allocation<'a> { rows_body: &'a [Vector3] }
```

Use locked inertia about the mass centre in body axes. Borrow in stable wheel order.
Keep positive rotor sign, unit axes, positive finite ratings and capacities,
nonnegative rotor inertia and existing monotone (absolute rad/s, N m) curve coverage
checks. Zero inertia requires an empty curve. `Config::new(Spec { vehicle,
allocation, period_s, gains }, capacity)` keeps caller capacities, validation order,
full-rank conditioning and existing inverse/pseudoinverse row checks. Below three
wheels require zero rows and no tracking. Simulation keeps 0–64 passive, 1–64 open
loop and 3–64 tracking. Control and simulation require exact symmetry, scaled
positive definiteness and physical principal minors including the planar tolerance.
Simulation additionally checks its inverse. Preserve slew's relative 10⁻¹² symmetry
check and averaging before physical tests. No common constructor silently repairs a
control tensor.

Slew's `Vehicle::new(caps, settle_s, Option<WheelPlan>) -> Result<Self, Error>`
accepts `WheelPlan::Array` with hardware, allocation, headroom fractions in [0,1)
and explicit initial axial momenta (N m s), or `WheelPlan::BodyTriad` with shared
hardware and supplied inertial H. Keep `plan` and `direct` signatures. For the array
require a well-conditioned fixed pseudoinverse validated as in control, flat motors,
at least three wheels, zero endpoint rates, no disturbance and one row per wheel.
Reuse the same validated allocation in control and slew.
Reject unsupported curves or allocation. Use agility `prepare_into(vehicle,
allocation, policy, buffers) -> Result<Prepared, Error>` for allocation rows
transformed by inertia. Use envelope `Tables::prepare(vehicle, allocation, policy)
-> Result<Tables, Failure>` for projections, motor links and margins. Keep existing
prepared fan and minimax APIs. No target inherits a host size limit.

For axes A (3×n), right inverse B and initial vector h₀, derive inertial H = R₀ A h₀
once at departure. Sum in wheel order from positive zero. For redundant arrays use
b = h₀ + B(0 − A h₀) and h = b + B(Rᵀ H − 0). Three independent axes give a
unique solution with b = 0 and h = B Rᵀ H. At zero H return b directly.
Use the same allocation, H and bias through direct and every detour leg.

Check raw initial capacities and require |bᵢ| < usable Lᵢ for **every** H.
Slew reports the first such violation as `NullBias(i)`, corresponding to
ground timing's refusal of initial null momentum outside its usable range.
Raw and endpoint overflow use `Capacity`. Both rest endpoints allow 10⁻¹² N m s above Lᵢ. Reject a nonfinite result or an
initial reconstruction error greater than
64 ε (|h₀ᵢ| + |bᵢ| + ‖Bᵢ‖ ‖A h₀‖), with ε = 2⁻⁵². This allows rounding in the
two rotations and projections, scaled by the row norm near the rank cutoff.
A three-row inverse within control's row tolerance can still fail to reproduce
the supplied state.

At zero H use directional sizing. With d = 180/π use d(Lᵢ+bᵢ), d(Lᵢ−bᵢ)
and (d × rating) × (1 − torque headroom) as in ground agility. Refuse saturation even when H vanishes. Otherwise use untransformed B rows,
bias, norms and links in stored sizing. Own host tables and labels before borrowing
one motor view per plan. Sort rows lexicographically by binary64 total order
(−0 before +0). Identical rows share the lowest usable torque, then the lowest
wheel index. Each wheel retains its own margin. Preserve lexical label ties.
This matches small maps on OTP 29. Larger hash maps can traverse tied constraints
in a different order. Rust always uses the stated sort. Refuse infeasible
or unsupported cases. Return ordered n-element initial and final momenta. Preserve
the exact body-triad path with supplied inertial H, zero null bias and direct
component arithmetic including signed zeros.

## Dependency edges

Use the short crate names below with the prefixes in [members](../crates/members).
The table records the design baseline and additions, including the implemented vehicle edges. All other workspace edges stay in place.

| Caller | Class · Mix owner | Current dependencies | Add |
| --- | --- | --- | --- |
| events_access | Host · orbital_events | orientation | trajectory |
| sgp4_ephemeris | Host · orbital_sgp4 | New crate | sgp4_model, trajectory, orientation |
| vehicle | Portable · orbital_attitude | New crate | foundation_rotation |
| control | Portable · orbital_attitude | foundation_rotation, wheel_plant (dev only) | vehicle |
| agility | Portable · orbital_attitude | foundation_rotation | vehicle |
| envelope | Host · orbital_attitude | foundation_rotation, agility | vehicle |
| slew | Host · orbital_attitude | foundation_rotation, agility, envelope, control (dev only) | vehicle |
| simulation | Host · orbital_attitude | foundation_rotation, control, trajectory | vehicle |

Events reaches Astro directly and SGP4 reaches it through Orbit Data. Neither
requires a reverse edge. Vehicle sits below all five attitude callers and imports
only portable rotation. No portable crate imports a host crate. Local wrappers
own foreign trait implementations. Control uses the free `decode_reference`
function because neither the array nor the shared reference is local to control.

## Evidence before each switch

| Boundary | Required comparison | Rollback with callers |
| --- | --- | --- |
| Reference | Reject swapped units at compile time. Feed nonidentity, moving slew with both derivatives nonzero through control with no caller conversion. Compare joins, terminal, signs, invalid rows and target words. | Restore tuple and local reference. |
| Orbit | Check both endpoints and adjacent times, gaps, leap labels, projected collisions, negative delays, unavailable velocity and exact report bytes. Compare position bits and independent polynomial and J2 velocities, extending the [step test](../crates/orbital_j2/src/lib.rs). | Restore concrete providers. |
| Access | Match ordered windows, roots, brackets, budgets and errors. Query SGP4 through refinement and check station windows against independent ground brackets and PyERFA states within 2×10⁻⁸ km and 2×10⁻⁹ km/s per component. | Restore coupled Arc and ground frame path. |
| Torque | Add magnetic torque from an external crate. Check zero load, no-tape input, conservation, analytic impulse, forced rejection and diagnostics on/off. | Restore built-in flags and stage calls. |
| Controller | Replay simulated sensors → estimator::Filter → control. Inject dropout, delay and biased wheels. For identical applied commands require identical physics despite different predictions. Check terminal and open-loop failures. | Restore mode loop and matched replay. |
| Vehicle | Plan, control and simulate one pyramid. Compare equal H with different null biases including a saturated wheel at zero H, infeasible detours, singular axes, asymmetry and old triad bits. | Restore consumer-specific inputs and triad sizing. |

Apply the [verification plan](rust_interface_callers.md#verification-across-callers)
to every switch. Require a matched bitwise differential and preserve independent
oracles, target budgets, artifact identity and retry behavior.

OTP retains public APIs, distribution, recovery and evidence. No changes to paused
studies, decision authority or operational readiness.

Leave navigation and its sealed profile, both Sqrt traits, local matrices, ordered
dot and norm reductions, root finders, Vallado arithmetic, closed choices such as
`Refinement` and `link_pass` callbacks alone. No registry or all-purpose spacecraft
owner.
