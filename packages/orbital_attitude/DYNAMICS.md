# Propagating a spacecraft attitude

See the [pilot review](../../docs/feature_set/shared_rust_pilot_review.md) for build compatibility and the tested ground rollback.

Mix builds the Rust kernel with Rust 1.91 or newer. A run covers a positive duration in seconds. Use an Earth J2000 or GCRF frame and a continuous interval in one epoch scale. Split UTC runs at leap seconds. The orbit and guidance sources must match the initial frame, centre and time scale. All data comes from the caller or local providers.

See the [tracking baseline](docs/dynamics_baseline.md) for replay fixtures, independent checks and performance budgets.

Ground propagation and standalone replay use the same [portable Rust step](docs/tick_contract.md).
The [host simulator](../../docs/rust.md#host-attitude-simulation) accepts
custom external torques from Cargo callers. Ground uses the built-in model
with spin 7.292115 × 10⁻⁵ rad/s, solar radius 695700 km and flux 1361 W/m²
at one au. The adapter reads the native guidance and forcing rows on demand.

A single dirty-CPU NIF call covers the whole run. The simulator advances wheel momentum,
integrates the plant, samples history and accumulates diagnostics. Passive runs skip
control and retain the initial wheel momentum.

Active runs require a positive, normal binary64 tick period. A subnormal period or a
malformed reference quaternion returns `{:error, :invalid_input}`. Construct segments
with the profile helpers to normalize orientations. Overflow in a wheel request now
returns `{:error, :numerical_range}` even when diagnostics are disabled. Previously
clipping could hide this failure when no history was requested.
Overflow in the tracking rate-error norm now also returns
`{:error, :numerical_range}` with diagnostics disabled.

## A spinning bus and a controlled hold

```elixir
alias Orbital.Attitude.{Dynamics, Profile}
alias Orbital.Attitude.Dynamics.{Model, Result}
alias Orbital.Foundation.{Epoch, Frame}

frame = Frame.earth_inertial_j2000()
initial = %{frame: frame, epoch: Epoch.new!(0, :utc),
            quaternion: {1, 0, 0, 0}, angular_velocity_deg_s: {0.1, 0, 0}}
wheels = for axis <- [{1,0,0}, {0,1,0}, {0,0,1}] do
  [axis: axis, max_torque_nm: 0.04, capacity_nms: 0.2,
   max_speed_rad_s: 200 * :math.pi(),
   torque_speed: [{0, 0.04}, {100 * :math.pi(), 0.04}, {200 * :math.pi(), 0.02}]]
end
model = Model.new!(inertia_tensor_kg_m2: [[3,0,0.1],[0,4,0],[0.1,0,2]],
                   wheels: wheels, bias_nm: {0, 1.0e-6, 0})
{:ok, drift} = Dynamics.propagate(model, initial, duration_s: 600)
{:ok, pulse} = Dynamics.propagate(model, initial, duration_s: 1,
                                 wheel_command: [0.001, 0, 0])
target = Profile.new!(frame, :utc, [Profile.hold(0, 600, initial.quaternion)])
{:ok, run} = Dynamics.propagate(model, initial, duration_s: 600,
  tracking: [profile: target, sources: %{}, omega_n: 0.2, zeta: 1],
  tick_s: 1, step_s: 2, settle_s: 60)
last = Result.at(run, run.count - 1)
{:ok, achieved} = Profile.evaluate(run.profile, %{}, 42.5)
```

Use `run.final_state` as the next initial state. The initial `wheel_momentum_nms` list defaults to zeros in declared axis order. Each wheel stores relative axial momentum h in N m s. Open-loop commands give constant requested rates of change of h in N m. Passive runs preserve h, including its gyroscopic effect. The optional body bias is in N m and defaults to zero.

## Environmental torques

Use the [circular source and nadir profile](README.md#a-reference-profile) from the profile example with the same initial frame and epoch as above. This illustration adds synthetic constant density and a fixed geocentric Sun. The provider test in [disturbances_test.exs](test/disturbances_test.exs) instead uses a J2 trajectory, analytic solar ephemeris and exponential atmosphere.

```elixir
plate = %{normal_b: {1,0,0}, cop_b_m: {0,0,0.15}, area_m2: 0.8,
          cd: 2.2, rho_spec: 0.3, rho_diff: 0.2}
bus = Model.new!(inertia_tensor_kg_m2: [[3,0,0],[0,4,0],[0,0,2]],
  plates: [plate], wheels: wheels, gravity_gradient: true, drag: true, srp: true)
orbit = fn times ->
  with {:ok, rows} <- source.orbit.(times) do
    {:ok, Enum.map(rows, &Map.merge(&1, %{density_kg_m3: 1.0e-13,
                                          sun_position_km: {149597870.7,0,0}}))}
  end
end
{:ok, pose} = Profile.evaluate(profile, source, 0)
{:ok, nadir} = Dynamics.propagate(bus, Map.merge(initial, pose),
  duration_s: 60, orbit: orbit, tape_step_s: 10,
  tracking: [profile: profile, sources: source])
```

Each switch defaults to false. Any enabled environmental torque needs an ordered batch of maps with a `state` (StateVector in km and km/s). Drag requires positive `density_kg_m3`. SRP requires `sun_position_km` in the same axes. The default 30 s grid includes both endpoints. Cubic Hermite position and its derivative, linear Sun position and log-linear density supply intermediate stages. This smooths weather jumps. Refine the tape separately from integration tolerance and split at known discontinuities. The supplied orbit receives no force feedback.

* Point-mass gravity gradient is 3μ/r³ times n × Jn, with n the body-frame radial direction. No J2 torque is included.
* The drag force opposes velocity relative to rigid atmospheric rotation at 7.292115e−5 rad/s about inertial +Z. Its magnitude is dynamic pressure times Cd times front-facing projected area.
* Solar pressure uses 1361 W/m² divided by light speed at 1 au, inverse-square range and visible fraction for uniform apparent solar and spherical Earth discs. With s toward the Sun, plate normal n, incidence u = max(0,n·s), specular fraction S and diffuse fraction D, force is −P A u [(1−S)s + 2(Su+D/3)n]. The remaining fraction is absorbed.
* Fixed plates are one-sided. Each moment is the body-frame centre-of-pressure offset from the mass centre crossed with force. There is no self-shadowing, thermal recoil, magnetic field or articulation.

## Dynamics and tracking

The active Hamilton quaternion q maps body to inertial axes. Rates in the profile are spatial degrees/s. Internally ω is in body rad/s, J is the constant signed inertia matrix about the mass centre with rotors locked, and A has unit wheel axes as columns. The equations are

```text
dq/dt = q ⊗ (0,ω) / 2
J dω/dt = τexternal − A dh/dt − ω × (Jω + Ah)
H = R(q)(Jω + Ah)
```

Guidance samples the [profile laws](README.md#rates-and-transitions) at controller
ticks in batches, including the terminal epoch. Declare the source derivatives
on each law independently of the disturbance tape. For example,
`Law.nadir(:none, source: [orbit: :jerk])` reads position, velocity,
acceleration and jerk once per tick. Without jerk, an acceleration-capable
LVLH source needs two additional epochs for the rate difference. A source
with only position and velocity needs four additional epochs for LVLH.
Provide the corresponding coverage beyond both ends of the run.

At each tick the controller transforms reference rate and acceleration to current body axes as w and a. For the vector part e of the shortest quaternion q⁻¹ ⊗ qref, it requests

```text
τ = J [2ωn² e − 2ζωn(ω−w) + a − ω × w] + ω × (Jω + Ah)
```

The first nonzero quaternion component is made positive, including a deterministic half-turn tie. Tracking assumes perfect state knowledge. The profile, history and final state are simulated plant truth. They provide no sensor or estimation evidence. Disturbances are left uncompensated. Reference acceleration switches take effect on the next tick. The command is held for one tick, shortened at the final epoch. Defaults are 1 s, ωn = 0.2 rad/s and ζ = 1. For resolution aim for ωn T ≤ 0.2. The linearized sampled double-integrator stability check requires 0 < ωn T < min(4ζ,1/ζ). Nonlinear convergence under saturation is not guaranteed.

Tracking needs three independent axes. Allocation uses the unique inverse or a minimum-norm pseudoinverse for redundant wheels. Requested rotor torque is −A⁺τ. The rated cap applies in either direction. An optional non-increasing motoring curve covers zero through capacity. Supply axial `rotor_kg_m2` or derive it from capacity divided by `max_speed_rad_s`. Evaluate the curve at the greatest speed reachable in the commanded direction under the requested torque after clamping it to the rating, subject to capacity during the hold. This includes a reversal through zero. Pure braking retains rated torque. Finally limit the rate to keep h within capacity for the entire hold. When capacity binds, the reduced torque applies for the entire hold. Wheel momentum advances exactly under that constant rate. Clipping counts and durations describe prevented demand, including overlapping causes. They do not measure residence at a hard stop. These are ideal net torques. The model omits drive losses, friction, electrical power, unloading, jerk, flex, sensors and measured settling.

## Standalone simulation

The [host Rust library](../../crates/orbital_attitude_simulation/src/lib.rs)
runs the same plant and controller as the [dirty CPU adapter](native/dynamics/src/lib.rs).
See the [Cargo example](../../examples/attitude_simulation_consumer/src/main.rs)
and [build and replay instructions](../../docs/rust.md#host-attitude-simulation).
The Rust caller supplies body rates in rad/s, prepared wheel allocation rows
and any sampled reference or orbit. Elixir continues to prepare these inputs
from spatial rates, profile laws and providers. The adapter borrows the tapes
and fills the profile and optional history binaries in one propagation call.

The [standalone measured example](../../examples/attitude_simulation_consumer/src/measured.rs)
binds simulated instruments, an attitude filter and a replaceable controller.
Only the sensor model receives the physical state as input to this chain.
The plant limits raw requests against physical momentum. Its diagnostics
are evaluator truth. The ground interface retains the three built-in modes.

## Accuracy, limits and results

The [Dormand–Prince 5(4) pair and Shampine quartic extension](https://docs.scipy.org/doc/scipy/reference/generated/scipy.integrate.RK45.html) use elapsed seconds. Error is the component RMS of embedded differences divided by absolute plus relative scale before quaternion projection. Rotations use unit quaternions. Accepted and interpolated quaternions are normalized. A rejected step consumes the attempt budget. Control boundaries restart integration.

| Option | Default | Meaning |
| --- | ---: | --- |
| `rtol` | 1e−10 | Relative tolerance |
| `atol_q` | 1e−12 | Quaternion component |
| `atol_rate` | 1e−13 | Body rad/s |
| `atol_impulse` | 1e−12 | Inertial N m s |
| `min_step_s`, `max_step_s` | 1e−9, 30 | Internal bounds, shorter boundary steps allowed |
| `max_steps` | 2000000 | Attempts, up to ten million |
| `step_s` | 1 | Output cadence, an integer multiple of the control period when actuated |

Each grid allows a million intervals. The final node is always included. The returned Profile stores 64 bytes per node and supports [AEM export](README.md#sampled-dynamics-and-exchange). Its normalized cubic Hermite interpolation has separate cadence error. Check midpoints with finer output. Half-turn ambiguity and excessive endpoint rates cause rejection. Endpoints cannot identify every hidden turn.

`Result.at/2` returns the body rate, wheel momenta, speeds (nil without rotor inertia), demanded and applied wheel and body torque, each disturbance, tracking errors, inertial momentum H, integrated inertial external impulse L, locked energy ½ωᵀJω and pre-normalization defect. Energy excludes relative rotor motion. Torque at a tick is right-sided except at the terminal sample, which retains the last hold. Tracking errors are zero without tracking. The maximum residual compares H−H₀ to L at output nodes. Wheel peaks include every tick, and tracking maximum and RMS include ticks at or after `settle_s` (default zero) and the final endpoint. The integrator's maximum norm defect covers accepted steps.

Set `diagnostics: false` to omit history (limit 512 MB). Summary, stage timings in microseconds, final state and profile remain available. Invalid model or run arguments raise. Numerical failures return `{:error, reason}` with atoms such as `:step_limit`, `:step_underflow`, `:numerical_range` and `:ambiguous_attitude_interval`. Source errors and unknowns pass through unchanged. The ordered stream `Dynamics.propagate_many(jobs)` accepts triples of model, initial state and options, defaults to one worker per scheduler and disables history by default. Run `MIX_ENV=prod mix run bench/dynamics.exs moving 64` from this package to measure a fleet day.
