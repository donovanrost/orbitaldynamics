# Orbital.Attitude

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

Run `tools/test orbital_attitude` from the repository root.
