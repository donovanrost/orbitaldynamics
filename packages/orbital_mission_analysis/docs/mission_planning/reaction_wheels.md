# Reaction-wheel momentum and unloading

The optional `reaction_wheels` resource model screens prescribed attitude paths
against rotor momentum and motor torque limits. It carries signed wheel state
through acquisition, tracking, settling, idle time, terminal return, execution
replay and replanning. It supports arbitrary configured missions; the checked-in
example uses invented hardware, not Reflect Orbital specifications.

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

Set `wheel_timing_resource_id` on the attitude asset to use directional limits.
With zero total momentum and no external torque, the gyroscopic term vanishes.
A fixed body axis e therefore requires H = −Je s and Hdot = −Je ds/dt, where J
is the body inertia tensor and s is angular speed in rad/s. This holds even
when Je points away from e. Brake, central slew and ramp use their own axes.
The fixed-axis profile gives a feasible nominal duration under these assumptions.
Replay checks the actual sampled momentum, disturbance and motor demand.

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
