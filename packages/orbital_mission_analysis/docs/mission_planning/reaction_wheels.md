# Reaction-wheel momentum and unloading

The optional `reaction_wheels` resource model screens prescribed attitude paths
against rotor momentum and motor torque limits. It carries signed wheel state
through acquisition, tracking, settling, idle time, terminal return, execution
replay and replanning. It supports arbitrary configured missions; the checked-in
example uses synthetic hardware.

## Run the examples

```sh
MIX_ENV=test mix orbital.mission.wheels --output-dir tmp/wheel_cases
MIX_ENV=test mix orbital.mission.operations \
  --scenario priv/studies/wheel_momentum_operations.json --output-dir tmp/wheel_ops
```

Use fresh output directories. The first command writes three complete reports,
a compact comparison and a README. An intentionally violated case passes the
quality check when the planner correctly rejects it. The second executes a
maintenance activity and service in two simulated cycles. Compact observations
are in [reaction_wheel_observation.json](reaction_wheel_observation.json).

| Case | Expected behavior |
| --- | --- |
| Feasible 60° principal-axis slew and return | Wheel demand peaks at ±1.745329252 Nms; final momentum is zero without external torque |
| Stationary body, 0.02 Nm disturbance, 100 s | Required wheel momentum reaches 2 Nms, exceeding the 1 Nms limit; no usable plan |
| Same disturbance, external unloading torque −0.055 Nm for 20 s | Final momentum is 0.9 Nms; unloading and service both fit |

The unload reserves 20–40 s, consumes one maintenance token and draws 12 W. The
service reserves 70–80 s, consumes one service token and draws 2 W. With an initial
10 Wh battery, final energy is 9.927777778 Wh. Execution boundaries at 60 s and
90 s carry wheel momentum of 0.1 and 0.7 Nms respectively; the final horizon
forecast remains 0.9 Nms. Completing maintenance never resets wheel momentum.

## Configuration and units

See [wheel_momentum_planning.json](../../studies/wheel_momentum_planning.json).
An asset may have one array. Supply at least three unit spin axes in
`wheel_axes_body`. List signed `initial_momentum_nms`, positive
`momentum_capacity_nms` and positive `max_motor_torque_nm` in the same order.
Disturbance and external unload torques have three body components in Nm.
The model normalizes unit-length roundoff up to 1e−10 and reports the axes.
With the axes as columns of A, the reciprocal Frobenius condition number
of AAᵀ must be at least 1e−10. Parallel wheels are allowed if the array spans
three dimensions.

The signed symmetric `inertia_tensor_kg_m2` is expressed in the same body
frame. For instance, `[[3,1,0],[1,3,0],[0,0,3]]` represents moments 4, 2, 3
kg m² rotated 45° about Z. A separate [net body torque box](rigid_body_torque.md)
is optional. Its tensor must match when present. Model a static failure by
omitting the failed unit and its entries from the active array and design.
Supply the intended spacecraft inertia unchanged. The omitted unit contributes
no residual rotor momentum, catalog mass or power. Runtime failures are outside
the model.

An unload request has type `momentum_unload`. Its selected mode must declare
`parameters.momentum_unloading: true` and match a configured `unload_modes` entry.
External torque must fit `max_unload_torque_body_nm`. Body rate and acceleration
must remain below 1e-8 degrees/s and degrees/s² at sampled checks. An ordinary
mode cannot silently apply unloading torque. The generic `fixed_attitude` model
provides explicitly declared inertial pointing tasks without optical claims.

The original example uses an explicit protected maintenance reservation. The
optional [automatic maintenance search](automatic_maintenance.md) can instead
choose placement and duration/mode alternatives from declared requests. It checks
maintenance together with services, avoiding rejection of a necessary prefix.
It does not synthesize unloading direction, actuator availability or engineering
parameters from scratch.
Static budgets and battery mode loads account for declared costs; wheel torque
is not automatically converted into electrical power or propellant consumption.

## Dynamics and checks

Let R map body vectors to inertial vectors, A contain the wheel axes, I be body
inertia tensor, ω be body angular velocity and h the signed rotor momenta.
The model evolves total inertial angular momentum:

```
L_start = R_start (I ω_start + A h_start)
L_end   = L_start + R_mid (τ_disturbance + τ_unload) Δt
H_end   = R_endᵀ L_end − I ω_end = A h_end
Hdot    = τ_external − I α − ω × (I ω + A h) = A hdot
```

The last expression includes rotor gyroscopic coupling. Allocation converts
these body vectors to signed wheel momenta and motor torques. Rotor momentum is distinct from the body's Iω. With zero external
torque the update conserves total inertial momentum; nonzero body torque uses
midpoint quadrature. Unloading applies a declared external torque and may carry
momentum through zero. There is no clipping, reset or fictitious internal dump.

At each resource interval the model checks start, midpoint and end momentum and
motor torque with absolute comparison tolerance 1e-12 Nms/Nm. Resource cadence
comparisons remain visible in reports. Generated phase endpoints use one-sided
kinematics to avoid mixing acceleration phases. Checks are sampled, and external
torque integration during rotation has quadrature error; they do not certify
continuous feasibility. Missing kinematics produces unknown evidence.

A violated report retains counterfactual demand beyond capacity for diagnosis.
It cannot become an accepted plan snapshot. A finite declared execution state
outside an operating limit is retained independently of future planning success;
see [execution checkpoints](execution_checkpoints.md). State packets for
configured wheel resources require `wheel_momentum_nms`, mapping each model ID
to a signed vector in wheel order. Advance binds these values to the child
configuration's `initial_momentum_nms`; later revisions preserve them. Battery-only
missions retain their existing packet format and behavior.

### Compact replay of stationary holds

When a native battery session certifies trajectory coverage for the same
sampler, the platform kernel can also advance wheels on the shared grid.
Wheel-only assets use scalar replay. The stage times for `resource_wheels`
and `resource_battery` are included in `resource_sampled_replay`.

For a fixed attitude with zero body rate and acceleration, motor demand
is the projection of the disturbance torque. The kernel still rotates
momentum into and out of the inertial frame at each interval and checks
the midpoint as well as both endpoints. It uses the prepared unique or
pseudoinverse allocation rows. Endpoint states determine state extrema.

Moving phases, unloading, minimax allocation, unresolved midpoints and
tight budgets use scalar replay. If a hold fails a check, scalar replay
recomputes that hold from its incoming state to retain the first issue
and all subsequent margins. This optimization leaves slew timing unchanged.

## Evidence boundary

Known-answer tests cover constant disturbance, a costed external unload,
principal-axis slews, inertial conservation, gyroscopic motor demand, signed axes,
capacity rejection and state continuity through replay and revisions. They test
the declared equations and orchestration. The independent offline validator
now independently checks saved moving histories, motor demand, sampled limits,
phase bindings and execution handoff on declared kinematics with arbitrary
rank-three arrays. Missing kinematic evidence or unsupported configurations remain
**partial**. See [moving resource validation](moving_resource_validation.md) for
its conditional scope and independent numerical evidence.

This model omits wheel rpm conversion, active null-space management, magnetic field and
magnetorquer constraints, thruster geometry, propellant depletion, time-varying
aerodynamic/solar-pressure torques, friction, flexible dynamics, thermal derating
and closed-loop control error. External unloading availability is an assumption
in each named mode, not a demonstrated actuator capability.

Physical context: [NASA's small-spacecraft GNC survey](https://www.nasa.gov/smallsat-institute/sst-soa/guidance-navigation-and-control/)
describes reaction wheels and external momentum management;
[MIT's angular momentum and Euler-equation notes](https://ocw.mit.edu/courses/16-07-dynamics-fall-2009/5e1d8699338146e5127080b880b906d6_MIT16_07F09_Lec28.pdf)
provide the rigid-body dynamics background. These references do not validate this
implementation or the invented spacecraft parameters.

Independent numerical verification is now available with
`MIX_ENV=test mix orbital.mission.verify_wheels --output-dir tmp/wheel_verification`.
See the [frozen reference bundle](../../priv/validation/reaction_wheels/README.md)
and [recorded comparison](wheel_verification_observation.json). This verifies
finite declared dynamics cases, separately from saved-plan accounting checks.

## Allocation and slew timing

Set `wheel_timing_resource_id` on the attitude asset to the ID of its
`reaction_wheels` resource. Without this field the planner sizes the same
motion using the declared scalar caps. The resource independently checks
the prescribed path on each configured grid in either case.

### State and prediction

Timing starts with the configured signed rotor momenta and the declared
initial attitude and rate, including those supplied by an execution update.
Only the total inertial momentum L needs to be carried. For a fixed body axis
e and speed s, the body demand and its derivative are

```
H    = Rᵀ L − Je s
Hdot = τ − Je ds/dt − s e × Rᵀ L
```

Here J is the locked inertia in kg m², s is in rad/s and τ is the constant
body disturbance in Nm. The pseudoinverse also retains the initial null
component. In the absence of external torque L is constant even for a
nonprincipal turn. A new body orientation can redistribute momentum among
the wheels without changing L.

The predictor integrates Rτ with an eight-point Gauss–Legendre rule on each
assembled moving phase, including both park legs, and exactly on stationary
holds and switches. The fixed rule is intended for ordinary slews. Check
convergence independently for long multi-revolution brakes or ramps.
Tracking uses the trapezoidal rule on the saved attitude samples. Reduce
`profile_step_s` for rapid tracking under disturbance. A stationary
`momentum_unload` activity adds the declared mode torque over its duration.
The resource still checks stationarity, torque and capacity on its own grid.
The two predictions can differ by quadrature error.

### Limits on each phase

Use the signed wheel or facet row r, with c = r·Je. Over a fixed-axis arc
the projection of RᵀL is a constant plus a cosine and a sine. Timing takes
the extrema at the endpoints and any stationary points, and bounds speed
independently in [0, v]. The additional projected disturbance allowance is
δ = ‖r‖ ‖τ‖ times the **whole gap**, including any hold. This avoids a circular
dependence on the still unknown slew duration. A longer gap can therefore
give a more conservative bound. A purely stationary transition uses its
exact signed impulse instead.

For c positive, the lower wheel limit gives
v ≤ (usable capacity + null bias + minimum projection − δ) / c.
For negative c the opposite side binds. A positive stored axial momentum
can thus permit a faster positive turn. Perpendicular momentum can instead
consume torque. With g the maximum absolute projection of e × RᵀL plus δ,
each motor imposes

```
|c| a + g v ≤ usable torque − |r·τ|
```

The minimum duration within this box follows from the lower envelope of
the acceleration bounds and the controller caps. The solver checks active
corners, stationary points of angle/v + v/a and the triangular boundary
v² = angle × a. Braking and the final ramp have fixed endpoint speeds.
They bound the gyroscopic term over a full circle before checking momentum
on the actual arc. The ramp is evaluated backwards from the destination.
These are sufficient bounds for the assumed state, not an optimal-control
solution. A feasible trajectory can fall outside the box.

At **zero total momentum and zero external torque**, the original directional
arithmetic and phase clocks apply exactly. Zero wheel momentum alone is
insufficient when the body starts rotating. The following directional
limits describe this special case.

The optional resource field `allocation` selects one of two policies.

- **`pseudoinverse`** (default) uses B = Aᵀ(AAᵀ)⁻¹. Each step adds
  B(H_end − A h_start) to h_start and applies motor torque B Hdot. This keeps
  the initial null component b = h₀ − B A h₀ unchanged. For c = BJe, the
  rate limit of wheel i is (hmaxᵢ + sign(cᵢ)bᵢ)/|cᵢ|. Timing requires each
  |bᵢ| strictly inside its usable capacity. Replay can still screen biased states
  outside this timing domain.
- **`minimax`** chooses h = M(H) minimizing the largest |hᵢ|/hmaxᵢ.
  Initial and execution states must agree with M(Ah) within 1e−10 times
  each capacity. For c = M(Je) the rate limit is hmaxᵢ/|cᵢ|. Motor torque
  follows the directional derivative of M. At a boundary it uses the outgoing
  region at start and midpoint and the incoming region at the end. At zero
  momentum it uses M(Hdot). Samples can miss switches inside an interval.

Both policies limit acceleration to the smallest umaxᵢ/|cᵢ|. Zero coefficients
impose no constraint. With three independent axes both policies give A⁻¹,
which equals Aᵀ for an orthonormal triad.

Following [Markley et al., Maximum Torque and Momentum Envelopes for Reaction
Wheel Arrays](https://ntrs.nasa.gov/citations/20110015369), each nonparallel
axis pair gives a facet normal n by cross product. The minimum normalized
peak is the maximum over pairs of |n·H| / Σᵢ hmaxᵢ |n·aᵢ|. On the winning
facet, off-plane wheels reach that fraction of capacity with the required
sign. For more than two in-plane wheels the allocator minimizes their remaining
normalized peak in the plane. Collinear wheels share residual momentum in
proportion to capacity, respecting spin direction. These linear maps are
prepared once per array.

Optional wheel configuration fields `momentum_headroom_fraction` and
`torque_headroom_fraction` each reserve a fraction in [0, 1) for timing.
Both default to zero. In catalog designs, declare them as sourced parameters
with unit `1`. The resource still verifies against the full bound wheel
capacities. Headroom is a planning allowance for bias or other loads.

### Interpreting the results

With stored momentum or bias, minimax timing applies the momentum bound
to each facet gauge. For torque it bounds every distinct linear allocation
row, including regions the trajectory may never enter. This can cause a
jump in duration near zero total momentum. Each reported minimax momentum
margin uses the common upper bound on normalized peak demand.

The `wheel_timing` object on an acquisition or terminal motion gives the
predicted initial and final L and signed wheel lists in Nms. It includes
effective limits and binding constraints by phase, minimum usable margins
in wheel order, the impulse allowance, and the signed difference from
`zero_momentum_required_s` for the same layout. The comparison retains
mode-switch costs and can exceed the available gap. Saved commands keep
their original clocks. The schedule lists changed transitions under
`wheel_timing_changes`, with a null destination activity for a terminal.
The summary omits absolute differences of at most 1e−12 s to suppress
roundoff. Each transition retains the unrounded difference.

- `endpoint_momentum_exceeds_capacity` indicates an actual predicted
  endpoint outside the usable capacity.
- `wheel_envelope_exceeded` means the conservative bound failed. It does
  not establish that an actual motor will clip.
- `endpoint_rate_exceeds_limit` and `insufficient_transition_time` describe
  rate and time constraints.

### Numerical checks

Run `MIX_ENV=prod mix run bench/wheel_envelope.exs` in `orbital_attitude`.
Each array uses 54 cases, with normalized axes (±1, y, z) for y and z
in {−1, 0, 1} and L in {(0.03, 0.02, 0.01), (−0.01, 0.04, −0.02),
(0, 0, 0.1)} Nms. The 90° turns use the rotated tensor above, 0.2 Nms
and 0.1 Nm per wheel. The pyramid uses (±1,0,0.7), (0,±1,0.7) and the
six-wheel geometry is listed below. Each axis is normalized.

The duration ratio compares planned duration to a bisection estimate of
the fastest uniform scaling of the same profile. Each phase uses 257
samples, including the one-sided limits at switches. This sampled comparison
can miss region changes and does not establish a global optimum.

| Array and allocation | Minimum | Median | Maximum |
|---|---:|---:|---:|
| Pyramid pseudoinverse | 1.000 | 1.00003 | 1.003 |
| Pyramid minimax | 1.000 | 1.00090 | 1.017 |
| Six-wheel pseudoinverse | 1.000 | 1.00063 | 1.036 |
| Six-wheel minimax | 1.000 | 1.01943 | 1.278 |

For a common 0.04 rad/s, 0.02 rad/s² command, the all-region torque
bound divided by sampled peak one-sided minimax demand had median 1.021
and maximum 1.982 on the pyramid. On six wheels the median was 1.144
and maximum 3.448, for axis −(1,1,1)/√3 and L = (0.03,0.02,0.01) Nms.

The controlled tracking test uses a triad and a redundant pseudoinverse
array with a body bias of (1,−2,3) μNm, 5 ms ticks, 3 s settling and
flat torque limits. Maximum inertial momentum residual against integrated
impulse was 2.42e−14 Nms. Terminal L differed from prediction by at most
1.30e−12 Nms and wheels by 6.18e−10 Nms. Test tolerances are 1e−11,
1e−9 and 2e−6 Nms respectively. Neither sized command clipped. Forcing
the zero-load axial profile with −0.1 Nms already stored reached the
momentum limiter. These checks apply to the tested gains and trajectories.
The timing model excludes feedback error and speed-dependent motor derating.

### Comparing feasible durations

The table gives means for 90° rest-to-rest slews about 98 normalized integer
directions with max(|x|, |y|, |z|) = 2. It uses the example rotated tensor above,
0.2 Nms and 0.1 Nm per wheel, zero bias and headroom, no settling, and controller
caps of 100°/s and 100°/s². Normalize each listed axis before use.

| Axes | Pseudoinverse (s) | Minimax (s) | Sampled minimax/pseudoinverse rate ratio |
| --- | ---: | ---: | ---: |
| Pyramid (±1,0,√2), (0,±1,√2) | 19.655 | 17.728 | 1.000–1.391 |
| X, Y, Z, (1,1,1), (2,−1,3), (1,4,−2) | 13.512 | 10.906 | 1.106–1.588 |

With zero bias and proportional momentum and torque ratings, minimax attains
both directional envelopes. Other ratings can reverse the timing advantage.
For example, two parallel X wheels with 0.1 and 1 Nms, driven by 1 and 0.01 Nm
motors, share X demand equally under the pseudoinverse. Minimax sends 10/11
to the weak motor, reducing the acceleration cap to 55% of the equal split
when the other wheels do not bind. Optimizing torque independently would
break the prescribed momentum distribution.
