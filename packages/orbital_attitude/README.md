# Orbital.Attitude

The [pilot review](../../docs/feature_set/shared_rust_pilot_review.md) records where shared tracking has been verified.

Use one profile to answer where a spacecraft points, how fast it turns and
what a body-mounted instrument sees. Quaternions are active Hamilton
`{w,x,y,z}` rotations from **body to inertial**. Angular velocity and angular
acceleration are inertial vectors in degrees/s and degrees/s². Epochs are
seconds since J2000 in the specified time scale.

Mix builds the dynamics kernel with Rust 1.91 or later. See [rigid-body propagation](DYNAMICS.md) for passive drift, controlled tracking and wheel diagnostics.

## A reference profile

This example keeps payload +Z on radial nadir and +X along projected velocity.
The circular source supplies acceleration and jerk, so the law can compute
rate and acceleration at one epoch. Source keys identify geometry independently of the segment
interval. The same key can occur in multiple segments.

```elixir
alias Orbital.Attitude.{Law, Profile}
alias Orbital.Foundation.{Epoch, Frame, StateVector, Vector3}

frame = Frame.earth_inertial_j2000()
law = Law.nadir(:none, source: [orbit: :jerk])
profile = Profile.new!(frame, :utc, [Profile.law(0, 60, law, :orbit)])

source = %{
  orbit: fn epochs ->
    rows = for t <- epochs do
      c = :math.cos(0.001 * t)
      s = :math.sin(0.001 * t)
      r = {7000 * c, 7000 * s, 0}
      state = StateVector.new!(r, {-7 * s, 7 * c, 0}, Epoch.new!(t, :utc), frame)
      %{state: state, acceleration: Vector3.scale(r, -1.0e-6),
        jerk: Vector3.scale(state.velocity_km_s, -1.0e-6)}
    end
    {:ok, rows}
  end
}

{:ok, poses} = Profile.evaluate_many(profile, source, [0, 30, 60])
{:ok, reference} = Profile.reference(profile, source, 30)
omega_body = Profile.body_rate(reference)
```

`evaluate/3` returns a quaternion and angular velocity. `reference/3` adds
angular acceleration for a controller. Supply sorted epochs to `evaluate_many/3` or `reference_many/3` for batched guidance including acceleration.
The profile walks the segments once. Order-2 tracking laws request one row
per epoch, repeats included. Lower orders request each distinct stencil
epoch once per segment. Return a geometry map per requested epoch
in order, or an explicit error or unknown when coverage ends. Frame, centre
and time scale must agree. The library does no network lookup.

## Laws and mounts

`Law.inertial(q)` fixes the bus. For tracking, a mount quaternion maps body
coordinates to payload coordinates. The evaluator aligns payload +Z with the
primary direction, then projects the secondary direction onto the normal
plane to set +X. Use `Alignment.boresight/1` to recover the physical axis in
body coordinates. Roll becomes unknown when the normalized projection is
shorter than 1e-8. A vanishing bisector also has no commanded pose.

| Law | Geometry supplied with each state |
|---|---|
| `Law.nadir(:none)` | Position and velocity. Nadir points to the central body's centre. |
| `Law.nadir(:sun, provider: provider)` | Sun direction in the scene. Yaw can be arbitrarily fast near a radial Sun. |
| `Law.sun_track(:orbit_normal, provider: provider)` | Sun and orbital angular momentum. |
| `Law.target_track(:site, {:inertial, roll}, provider: provider)` | `scene` and `prepared_site` from `SphericalScene.site_constants/2`. |
| `Law.target_track({:spacecraft, id}, :nadir)` or `{:body, id}` | `targets` maps each id to a simultaneous state in the same frame. Relative position and velocity give the line of sight. |
| `Law.track({:bisector, :sun, :site}, {:inertial, roll}, provider: provider)` | The mirror normal bisects the scene Sun and site directions. |

Use the `mount:` option on tracking laws. `Law.resolve(law, state, geometry, false)`
requests orientation alone. The scene Sun is used as supplied. For a finite
distance target with parallax, provide the body's position and velocity.
`Orbital.Attitude.PassGeometry` offers LVLH and station tracking for pass studies.

## Rates and transitions

The primary unit vector z fixes transverse angular velocity through z × ż.
The projected secondary fixes the remaining spin λ around z. Differentiating
the spatial rate gives α = z × z̈ + λ̇z + λż. A constant mount changes only the pose.

Declare available derivatives with `source:` when constructing the law. The
lowest order among the directions used determines the whole law's order.
A missing promised derivative returns an unknown result.

| Source option | Geometry in addition to the state | Effect |
|---|---|---|
| `orbit: :velocity` (default) | None | Analytic nadir rate |
| `orbit: :acceleration` | `acceleration` in km/s² | Nadir and site acceleration, velocity and orbit-normal rates |
| `orbit: :jerk` | Also `jerk` in km/s³ | Velocity and orbit-normal acceleration, including LVLH |
| `targets: :acceleration` | `target_accelerations[id]` in km/s² | Relative acceleration when own acceleration is also present. Default `:velocity` gives relative rate |
| `environment: :rates` | `sun_direction_rate` or site spin | Analytic environment rates |
| `environment: :accelerations` | Also `sun_direction_acceleration` or site rotation model | Analytic environment accelerations |

For a time-independent position-only force, jerk is (∂a/∂r)v. A two-body
substitute would miss changes in the orbital plane. Supply derivatives of the
actual trajectory. Fixed and cached providers default to `:accelerations`,
others to `:none`. An explicit environment setting takes precedence.
The cached Sun uses the normalized linear position chord, outgoing at an
interior knot and incoming at the final node. A site's acceleration includes
centripetal acceleration and optionally `fixed_spin_rate` in rad/s². The
cached model freezes the LOD-adjusted TIRS spin at each epoch, omitting
precession, nutation, polar motion and LOD derivatives.

Order 2 needs only the requested epoch, so omit the fifth argument to
`Profile.law`. For lower orders supply a positive step h in seconds.
Order 1 differences analytic rates at ±h for acceleration. This includes
planner samplers without acceleration, velocity or orbit-normal laws without
jerk, relative targets missing either acceleration, and Sun sources with
only a first derivative. Order 0 (including supplied pointing) uses quaternion
log differences over three epochs for rate and five for acceleration. Allow
coverage through ±2h for those references. A stencil can cross a source knot
or segment boundary and always uses the same law.

### Checking the derivative

For a circular orbit of radius 7000 km and mean motion 0.001 rad/s at
820497700 UTC seconds since J2000, the checked-in cached environment gives
the following norms of analytic minus quaternion-log central rates (deg/s).
The site is at 10° N, 25° E with inertial +Z roll. The LVLH source supplies
centripetal acceleration.

| Half-step (s) | Site | Mirror | Sun yaw | LVLH |
|---:|---:|---:|---:|---:|
| 2 | 1.86e-9 | 1.36e-8 | 1.42e-8 | 3.56e-15 |
| 1 | 5.90e-10 | 3.54e-9 | 3.56e-9 | 1.49e-14 |
| 0.5 | 2.82e-10 | 1.03e-9 | 8.90e-10 | 1.41e-14 |
| 0.125 | 1.93e-10 | 2.41e-10 | 5.57e-11 | 3.95e-14 |
| 0.01 | 1.87e-10 | 1.93e-10 | 1.20e-12 | 4.79e-13 |

Halving the smooth Sun-yaw step reduces truncation error about fourfold.
The site and mirror approach the residual of the `fixed_spin` approximation.
LVLH shows roundoff as the interval shrinks. At internal Sun-table nodes
820584000 and 820670400, the central direction derivative spans two chords.
Its difference from the right derivative stays near 2.20e-10 and 8.09e-11
deg/s respectively for half-steps from 1 to 0.125 s.

### Checking angular acceleration

The [acceleration tests](test/acceleration_test.exs) compare spatial acceleration
with central differences of spatial rate. The synthetic orbit has a 7000 km
horizontal circle at 0.001 rad/s and a 500 km vertical sinusoid at 0.003 rad/s.
The close target passes at about 23 km. The cached site uses 10° N, 25° E at
820497700 UTC seconds since J2000. Entries are vector error norms in deg/s².
The last row extrapolates the two finest differences.

| Half-step (s) | LVLH | Sun yaw | Close target | Fixed site | Cached site | Cached mirror |
|---:|---:|---:|---:|---:|---:|---:|
| 2 | 5.27e-10 | 1.83e-9 | 1.14e-3 | 7.40e-9 | 1.62e-9 | 1.00e-9 |
| 1 | 1.32e-10 | 4.57e-10 | 2.87e-4 | 1.85e-9 | 4.02e-10 | 2.50e-10 |
| 0.5 | 3.30e-11 | 1.14e-10 | 7.17e-5 | 4.63e-10 | 1.08e-10 | 6.60e-11 |
| 0.25 | 8.24e-12 | 2.85e-11 | 1.79e-5 | 1.16e-10 | 9.43e-12 | 7.12e-12 |
| 0.125 | 2.06e-12 | 7.14e-12 | 4.48e-6 | 2.89e-11 | 1.18e-11 | 5.65e-12 |
| Richardson | 6.96e-17 | 1.07e-16 | 2.22e-10 | 3.22e-16 | 1.71e-11 | 7.85e-12 |

The close target's acceleration is 0.138 deg/s². Its larger truncation error
still decreases by about four per halving. The cached site and mirror level
off near 1e-11 deg/s² in this geometry. This includes frozen-spin error and
roundoff in differencing Earth orientations. It is not a global error bound.

### Transitions

`Motion.transition/3` accepts endpoint maps with `epoch_s`, `quaternion_wxyz`
and `angular_velocity_inertial_deg_s` string keys and rate, acceleration and
settling limits. It brakes the incoming rate, traverses a triangular or
trapezoidal minimum-time rest-to-rest eigenaxis slew, settles and ramps to
the requested final rate. The complete manoeuvre is constructive. Wheel
allocation and rigid-body torque checks can further constrain it.
`Wheels.interval/7` computes rotor momentum and motor demand.

With `agility: Dynamics.Model.agility!(model, run.final_state.wheel_momentum_nms)`
in the limits, timing uses the prepared wheel
array's signed initial momenta, inertia, torque and capacity limits, and
constant body disturbance. For a subsequent transition, pass the previous
`wheel_timing.final_total_inertial_nms` as a three-tuple under the source
key `:momentum`, updated for any intervening external impulse. Alternatively
supply a fresh hardware state at the new source. The planner handles this
through [wheel timing](../orbital_mission_analysis/docs/mission_planning/reaction_wheels.md#allocation-and-slew-timing).
The envelope can conservatively reject a feasible path. Zero total momentum
and zero disturbance recover the directional timing exactly.

Insert the resulting plan with `Profile.motion/1`. Use `Profile.hold/3` for
a stationary interval. Segments must be contiguous and ordered. The next
segment owns a shared boundary and the last endpoint is included. For one-sided
torque checks use `Motion.kinematics_at_phase/3` with the original phase clock.

### Directional wheel limits

`Motion.Agility.limits_for_axes(model, axes, rate, accel)` accepts an ordered
list of body-frame unit triples and declared limits in degrees/s and degrees/s².
It returns one `{rate, accel, rate_binding, accel_binding}` per input.
The axes are used verbatim. A zero projection imposes no limit. Strict
comparisons retain the earlier binding on equality, including declared caps.
Wheel labels start at one. The momentum allocation also sets motor demand,
even when unequal motor ratings would favor a different torque allocation.

For zero total momentum and zero disturbance, the detour planner sends all
nonzero candidate legs through one dirty CPU call. It computes margins only
for the winning route. Elixir keeps hardware validation, fan construction,
dependent directional phases, nominal timing and
route policy. This avoids a native call per axis in transition screens.
The model contains ordinary terms and travels unchanged between workers.

The [portable consumer](../../examples/attitude_agility_consumer/src/main.rs)
supplies wheel rows and facet gauges transformed by the symmetric inertia.
With `d = 180/pi`, usable capacity `L = capacity*(1-momentum_headroom)` and
null bias `b`, supply `d*(L+b)`, `d*(L-b)` and
`(d*motor)*(1-torque_headroom)` in wheel order. Preparation requires
`abs(b) < L`. Only the pseudoinverse retains null-space momentum.
At each fan level the first maximum absolute gauge projection wins.
See the [measurement and rollback notes](../../docs/rust.md#directional-wheel-limits).

### Stored momentum and disturbance

For nonzero inertial momentum or body disturbance, the
[host solver](../../crates/orbital_attitude_envelope/src/lib.rs) evaluates
fixed-axis brakes, slews and tracking ramps. The planner submits all nonzero
detour legs together. It visits results in route order and reports margins
for the winner. Dependent phases use the same solver individually. Saved
commands are diagnosed together without resizing or rejecting them.

The caller supplies body-frame momentum and axis, the full inertia tensor,
allocation rows or normalized minimax facet gauges, and the motor projections
with their per-wheel limits. The [example](../../examples/attitude_envelope_consumer/src/main.rs)
prepares an orthogonal triad. A sphere of radius disturbance norm times the
full gap bounds accumulated impulse. The solver combines separate extrema
of momentum and gyroscopic demand with peak speed and acceleration. This
can reject feasible trajectories. Timing minimizes duration within the
tested envelope and makes no global maneuver optimality claim.

Elixir validates the array, constructs the fan, checks endpoint wheel
allocations, rotates inputs and integrates disturbance on the executed
clock. It owns pure holds, callbacks, layout policy and report assembly.
See [measurements and rollback](../../docs/rust.md#stored-wheel-envelopes).

### Fixed-axis planning from Rust

The [host planner](../../crates/orbital_attitude_slew/src/lib.rs) emits the
direct phase clock for Motion after wheel binding. It checks closed angular
intervals using both endpoints and every interior sinusoidal extremum.
For static references without a rigid-body veto, a single dirty CPU call
constructs, sizes and compares the 40 candidate routes. The shortest wins,
then greatest minimum clearance, then first in generation order. Mixed
provider and rigid-body searches retain ordered callback and torque checks
in Elixir. The planner splices the selected legs into its wait layout.

The [standalone example](../../examples/attitude_slew_consumer/README.md)
uses one borrowed wheel array and fixed allocation for planning, control
and ideal simulation. Supply flat motors, ordered initial axial momenta and
rest endpoints for array planning. Preserve null bias even at zero total
momentum. Ground policy and minimax preparation stay in Elixir. See the
[verification and rollback notes](../../docs/rust.md#fixed-axis-slews).

### Detours around angular exclusions

Pass a prepared set on the limits of `Motion.transition/4` or `Motion.acquire/4`.
For example, a sensor on body +X must remain at least 10° from inertial +X.

```elixir
alias Orbital.Attitude.Motion
alias Orbital.Foundation.Quaternion
pose = fn angle, t ->
  %{"epoch_s" => t, "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, angle})),
    "angular_velocity_inertial_deg_s" => [0, 0, 0]}
end
set = Motion.KeepOut.new!([
  %{id: "sensor", axis: {1, 0, 0}, reference: {1, 0, 0}, low: 10, high: 180}
])
limits = %{max_rate_deg_s: 4, max_accel_deg_s2: 1, settling_s: 1, keep_out: set}
{:ok, plan} = Motion.transition(pose.(-45, 0), pose.(45, 150), limits)
```

Each rule bounds separation minus apparent radius in degrees. Use `high` for
a keep-in constraint. A moving reference can be a function of the closed
epoch interval `{a, b}` returning `{:ok, centre, radius_min, radius_max, drift}`
or `:unknown`. Supply a unit direction and enclose the entire interval, including
the angular drift of the centre. A point query should give the exact radius
and zero drift. The caller owns these bounds.

The constructor first fits the ordinary transition. For a demonstrated
violation it tries up to 16 single waypoints and 24 pairs on opposing sides
of the obstructing cap. Each leg ends at rest, so the next axis can change
without a rate discontinuity. Only the final leg settles. Feasible routes
are ordered by duration, decreasing minimum clearance and generation order.
The planner checks the entire swept arc using the extrema of a sinusoidal
dot product. It inflates the bounds for drift and radius variation, subdivides
uncertain intervals up to four times and requires 1e-8° clearance on new legs.

The certificate covers the original endpoints, braking, slews and ramping.
**It excludes stationary intervals**, including settling and the wait at park.
Check these separately against moving references. The mission path runner
also checks operating modes, other hazards and the full waiting interval.

A clear plan is unchanged. A repaired plan has a `keep_out` block with via
quaternions, required times and per-rule clearance lower bounds. Its
`slew_angle_deg` sums the legs and `eigenaxis_angle_deg` retains the original
angle. The repeated slew phases carry a one-based `slew_leg` within each route.
Wheel sizing uses each axis and the full gap impulse bound. Single-leg
wheel evidence uses `slew`. Multi-leg evidence uses `slew_legs` with
per-axis limits and margins. The reported maximum slew acceleration
excludes braking and ramping.

The default returns `{:infeasible, evidence}` for an excluded endpoint
(`endpoint_in_cone`), an immutable arc violation (`brake_or_ramp_violates`),
missing coverage (`cone_provider_unknown`) or an unresolved bound
(`keep_out_inconclusive`). `no_detour_within_window` and `search_exhausted`
describe only the tested candidates. A longer route or a different wait
strategy may succeed. The planner makes no global optimality claim.

Run `MIX_ENV=prod mix run dev/keep_out_corpus.exs` in this package for the
seeded comparison with an independent RK4 replay and a finite roadmap.

## Sampled dynamics and exchange

`Profile.sampled/1` accepts ordered `{epoch_s, quaternion, angular_velocity_deg_s}`
rows from propagation. The normalized cubic Hermite interpolant aligns
quaternion signs and differentiates the normalized curve for rates. Sample
often enough to resolve every turn. A half-turn ambiguity or an endpoint
speed times the interval of at least 180° is rejected. Endpoint samples alone
cannot detect unobserved turns between them.

```elixir
{:ok, bytes} = Orbital.Attitude.Aem.export(profile, source,
  step_s: 1, object_id: "2000-001A", object_name: "EXAMPLE",
  originator: "EXAMPLE", creation_date: "2000-01-01T12:00:00")
{:ok, sampled} = Orbital.Attitude.Aem.decode(bytes)
```

The adapter writes [CCSDS 504.0-B-2](https://ccsds.org/Pubs/504x0b2.pdf)
table 4-4 and annex F conventions. Frame A is inertial, B is the spacecraft,
quaternion order is x y z w and angular velocity is expressed in A. KVN
precision is sixteen significant digits. Each law, hold and motion phase has
its own block. The reader accepts this v2 subset for Earth EME2000/GCRF and
Moon EME2000/ICRF. Choose cadence by checking interpolation against the
original profile at intermediate epochs.

Use `Orbital.Attitude.Acm.decode(bytes, index)` or
`Orbital.Attitude.Acm.from_message(message, index)` to import a sampled ACM
history. The zero-based index defaults to 0. The same inertial frames are
supported, with Earth assumed when the center is absent. Frame B must be a
spacecraft-body frame. The adapter rotates reported body rates into A and
accepts rates derived from matched quaternion or Euler derivatives. It rejects
missing rates, gyro bias alone and ambiguous sample intervals. UTC and GLONASS
histories produce continuous TAI profiles.

Run `tools/test orbital_attitude` from the repository root.

The host [single-phase rotation](../../crates/orbital_attitude_phase/src/lib.rs)
replays one prescribed phase on the original ground clock for panel and
surface normals. The caller selects the phase and owns its endpoints.
See [orbit generation](../../docs/rust.md#orbit-generation).

## Solar array motion

The [host drive](../../docs/rust.md#array-articulation) predicts held moves
and stationary bounds for optional battery replay. The Elixir path below
remains independently executable.

`Orbital.Attitude.Articulation` solves travel-limited pointing and advances
a continuous angle and rate history. Supply ordered tuples of start, stop,
midpoint ray and command. Use `timeline/2` for body rays or `from_profile/4`
for inertial rays. The latter uses the same source as `Profile.evaluate_many/3`.
A nil command selects the drive default. See the
[drive configuration](../orbital_mission_analysis/docs/mission_planning/solar_generation.md#articulated-panels).

```elixir
alias Orbital.Attitude.Articulation
drive = Articulation.new!([1, 0, 0], %{"joints" => [
  %{"axis_body" => [0, 1, 0], "min_deg" => -170, "max_deg" => 170,
    "max_rate_deg_s" => 1, "max_accel_deg_s2" => 0.2,
    "initial_deg" => 0, "park_deg" => 0}
]})
rows = Articulation.timeline(drive, [
  {0, 10, {0, 0, -1}, nil},
  {10, 20, {0, 0, -1}, %{"kind" => "hold"}}
])
{:ok, [{angle_deg, rate_deg_s, acceleration_deg_s2, phase}]} =
  Articulation.evaluate(rows, 12)
```

`solve/4` takes a unit body ray and its explicit body-frame derivative.
It differentiates the selected smooth branch analytically. For a moving
body, rotate the inertial ray derivative into the body frame and subtract
the cross product of body angular velocity in radians/s with the body ray.
Rates at branch switches and singularities are not predictions of actuator
motion. Use `evaluate/2` for achieved rates across the entire timeline.
