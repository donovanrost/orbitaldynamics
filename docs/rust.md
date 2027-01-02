# Rust builds and ownership

See the [portable vector and rotation decision](rust_math_conventions.md) before sharing attitude arithmetic.

Consult the [foundation decisions](rust_foundations.md) for time, frames, units, matrices and ground calls.

For TAI, TT and GPS labels, use [Denbora](#continuous-time-coordinates).
Keep the exact requested stop and call `stop.since(start).seconds()?` only at
the solver boundary. Context revisions and civil resolution stay with the caller.

Run these commands at the repository root. The [virtual workspace](../Cargo.toml)
contains sixteen portable libraries, forty-four host libraries, one test support crate and a bench
observation harness. It requires a host linker and Rust
1.91.0 or later. No Erlang, Rustler, registry cache or network is needed after
toolchain installation.

```sh
cargo tree --locked --offline
cargo build --locked --offline
cargo test --locked --offline
cargo test --release --locked --offline
cargo fmt --check
cargo clippy --all-targets --locked --offline -- -D warnings
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --locked --offline
```

CI tests the workspace on 1.91.0 and 1.100.0. It also runs
`cargo test -p orbital_orientation --locked --offline` on 1.86.0 to preserve
the independent Earth orientation caller's minimum. A separate step checks
the SGP4 library, its standalone example and its release adapter at 1.86.0.
Use 1.100.0 with rustfmt and Clippy for the same lint results as CI. Newer versions may add warnings. No root toolchain
or Cargo configuration overrides the compiler selected by Mix developers.
For the optional release links on the pinned toolchain, run

```sh
rustup target add thumbv7em-none-eabihf
tools/check_portable_targets
tools/check_control_target
packages/orbital_data_storage/dev/check_recorder_target
packages/orbital_resources/dev/check_energy_target
packages/orbital_resources/dev/check_projection_target
```

The first helper checks portable libraries, test support and the harness library.
The second links a probe and replay for each Cortex-M profile under
`target/control_target`. A reachable panic calls an undefined symbol and there
is no allocator. The [target trial](../packages/orbital_attitude/docs/target_trial.md)
also audits the images and runs the replays in an emulator. Host and link checks
alone establish neither timing nor flight suitability.

## Continuous time coordinates

[Denbora](../crates/denbora/src/lib.rs) labels an instant by floor seconds
from 2000-01-01 **noon in the named scale** and a fraction in 0..10¹⁵ fs.
All three scales admit floor seconds from −2⁵² through 2⁵² inclusive.
Conversions check the destination too. An instant near a limit may fit
only one or two scales.

```rust
use denbora::{Error, Gps, Tt};

let start = Gps::from_nanoseconds(820_929_678_000_000_000).tai()?;
let tt = Tt::from_tai(start)?;
assert_eq!(tt.parts(), (820_929_729, 184_000_000_000_000));
assert_eq!(Gps::from_tai(tt.tai()?)?.nanoseconds()?, 820_929_678_000_000_000);
# Ok::<(), Error>(())
```

[TT(TAI)](https://aa.usno.navy.mil/faq/TT) adds 32.184 s to TAI.
[Nominal GPS](https://gssc.esa.int/navipedia/index.php/Time_References_in_GNSS)
subtracts 19 s. These are coordinate offsets. The caller owns realization
corrections such as TT(BIPM), broadcast clock errors and receiver bias.

| Instant | TAI seconds | TT seconds | GPS seconds |
| --- | ---: | ---: | ---: |
| GPS week zero, 1980-01-06 00:00 GPS | −630763181 | −630763148.816 | −630763200 |
| J2000.0, noon TT | −32.184 | 0 | −51.184 |
| Noon TAI | 0 | 32.184 | −19 |
| Navigation origin, noon GPS | 19 | 51.184 | 0 |

Add 630763200 s to the GPS coordinate for elapsed seconds since week
zero. Navigation uses signed i64 nanoseconds **from noon GPS**. Every tag
fits. Export checks for a subnanosecond remainder first (`Error::Precision`),
then checks the i64 limits (`Error::Range`). Neither path rounds.
The [orbit clock example](../examples/orbit_clock_consumer/src/main.rs)
replays a recorded estimate, dates a separate GCRF reference orbit and
checks inclusive expiry. One nanosecond later the tag is stale. One
femtosecond later the navigation clock cannot represent the query.

Subtract same-scale labels with `since`. Use `Interval::femtoseconds` or
`parts` for exact work and `seconds()?` only at a solver boundary.
Preserve the requested stop. No absolute floating-point projection is
needed for conversion or comparison.

Orientation on Rust 1.86 checks input bounds only. Revalidate converted
parts before another read. Trajectory retains split labels on dated clocks.
Neither reader has a GPS scale. Convert GPS to TAI first and keep local
scenario time and onboard correlation separate. Foundation's Elixir
`Epoch` and `TimeScale` use the same nominal offsets with unbounded integers.
`GnssTime` owns week labels and rollover. See the
[chronology study](architecture/chronology.md) for the existing readers.

Civil labels require a separate resolver with a caller-supplied leap
publication, coverage and ambiguity policy. Retain the original label and
publication identity with the resolved TAI instant for retry and replay.
Earth orientation, TDB models and provider selection remain separate.

## Checked vector inputs

[Neurri](../crates/neurri/src/lib.rs) is a dependency-free
portable library for Rust callers. Construct a point with
`Position::from_m([6_378_137., 0., 0.])?` and a relative offset with
`Displacement::from_m([2., 1., 3.])?`. Both expose `km()`. Use
`Velocity::from_m_per_s` for linear velocity and
`AngularVelocity::from_rad_per_s` for angular velocity.

Canonical inputs in km, km/s and rad/s preserve every finite binary64
value, including signed zero and subnormals. Metres and m/s convert by
one division by 1000. The conversion rejects nonzero magnitudes below
`1000.0 * f64::MIN_POSITIVE` to keep nonzero results normal. Earlier
rounding of a source value can affect the last bits. Errors identify
the first invalid component in array order.

The caller binds the frame, origin and epoch. Use the canonical arrays
for rotation or to seed the same force law with derivative values.
A one-metre perturbation corresponds to 0.001 km. Check computed vectors
again at the model boundary. These types carry no derivative or interval
information and do not change ground unit conventions.

## Dated moving frames

[Ardatz](../crates/ardatz/src/lib.rs) transforms right-handed Cartesian
coordinates with checked binary64 inputs. Call
`site_to_fixed.then(fixed_to_space)?.state(local)?` for a point and its
coordinate derivative. Use `point` for position alone and `displacement`
for an offset that only rotates. A specialist can prepare a path once
and reuse these operations for each sample at the same epoch. There is
no derivative scalar or interval arithmetic in this interface.

The caller supplies motion, an exact Denbora epoch and a key unique to
one immutable context revision. Ardatz checks origin and axes instances
and the stamp. Use `bind` to check both ends of a supplied transform.
The caller must establish the physical meaning of the motion, including
for coincident endpoints. The [moving station](../examples/moving_frame_consumer/README.md)
shows the rate sign, units and independent velocity check. The
[frame study](architecture/frames.md) records the ground conventions.

## Point-mass acceleration and local derivatives

The [standalone example](../examples/grabitate_consumer/src/main.rs) uses
[Grabitate](../crates/grabitate/src/lib.rs) and Neurri directly. Supply the
position from the attracting centre. The caller checks origin, axes and epoch.

```rust
let earth = grabitate::PointMass::from_km3_per_s2(398_600.441_8)?;
let r = neurri::Position::from_km([6000., 3000., 2000.]).unwrap();
let a = earth.acceleration(r)?.km_per_s2();
let j = earth.position_jacobian(r)?.per_s2();
let d = neurri::Displacement::from_m([1., -2., 0.5]).unwrap();
let along = earth.directional(r, d)?;
```

All three calls evaluate −μr/(q√q), q = r·r, in host binary64. The two
specialist calls propagate forward derivatives through the same expression.
The Jacobian has acceleration rows and position columns in s⁻². Along
r + ud with dimensionless u, the first and second derivatives have units
km/s². Scaling d by 0.001 scales them by 0.001 and 0.000001. Results retain
the model and canonical inputs. Keep original SI evidence separately.

The origin is singular. The library checks the squared radius, cubed radius,
force scale and requested derivative scales for normal range. A derivative
can fail even when the value succeeds. See the library docs for exact limits.
The [analytic checks](../crates/grabitate/tests/law.rs) use absolute component
budgets scaled by μ/ρ² for acceleration, μ/ρ³ for the Jacobian and
μ|d|/ρ³ and μ|d|²/ρ⁴ for the first and second directional derivatives,
respectively, with ρ = |r|. No single precision, extended precision,
intervals, reverse mode, full Hessian or propagated sensitivities are exposed.
Results may differ from `orbital_j2` in the last bits. That ground path
retains its `powf` operation order for replay. Undo this
addition by removing the package, consumer and registrations together.

## Dated point-mass orbits

The [standalone orbit example](../examples/orbita_consumer/src/main.rs)
needs only `orbita`. Use Rust 1.91 or later on a host with a linker.
Add `orbita = { path = "/path/to/repo/crates/orbita" }` under
`[dependencies]` or [pin a Git revision](#use-from-another-cargo-project).
The library re-exports the original frame, time, quantity and model types.

```rust
use orbita::*;

let epoch = Tai::new(536_500_800, 1)?;
let earth = PointMass::from_km3_per_s2(398_600.441_8)?;
let s = (earth.km3_per_s2() / 35_000.).sqrt();
let initial = At {
    frame: Frame(EarthCentre, Gcrf),
    stamp: Stamp { epoch, context: Context(17) },
    value: State {
        position: Position::from_km([6000., 3000., 2000.]).unwrap(),
        velocity: Velocity::from_km_per_s([-s, 2. * s, 0.]).unwrap(),
    },
};
let orbit = Orbit::new(earth, initial)?;
let stop = epoch.checked_add(Interval::from_seconds(600)?)?;
let end = orbit.propagate(Run(1), stop)?;
let sample = end.state();
```

Supply resolved TAI from noon on 2000-01-01 TAI and Earth-centred GCRF
coordinates. The literal inputs above are finite. Handle Neurri errors
for external data. The caller assigns a context key to each immutable
revision and a fresh run key to each invocation. Reusing both keys on
identical inputs is undetectable. The input stamp declares provenance.
Only the [solver adapter](../crates/orbita/src/lib.rs) can construct a
propagated result. Use `end.check(Run(1), &orbit, stop)?` to compare
the run, μ, initial epoch, revision, all six initial component bits and
requested stop. The returned sample is a detached copy.

| Operation | Host arithmetic and limits |
| --- | --- |
| Admission | Check the initial force even for a zero duration. Subtract exact labels before projecting to binary64. Negative intervals fail. A 1 fs arc works, while 600 s plus 1 fs fails with `Error::Time(TimeError::Precision)`. The original stop is retained. |
| Propagation | Autonomous point mass, binary64 DOP853 with automatic first step, absolute tolerances 10⁻⁶ km and 10⁻⁹ km/s and relative tolerance 10⁻¹². Steps range from 10⁻⁶ to 300 s with shorter landings allowed. One million attempts, no interior stops, history retention or derivative setup. |
| Local force | `end.force_jacobian()?.value().per_s2()` gives acceleration rows by position columns in s⁻². Pass a GCRF displacement with the terminal stamp to `end.force_directional` for first and second directional derivatives. Both preserve the producing result and reuse [Grabitate](#point-mass-acceleration-and-local-derivatives). |

A force failure during integration preserves the trial error under
`Error::Solver`. An unavailable partial such as `ForceError::Range(Quantity::Jacobian)`
leaves the endpoint usable. These derivatives hold μ fixed at the
accepted position. They provide no state transition matrix or derivative
through adaptive steps, events or switches. There is no extended precision,
interval, embedded or civil-time support in this host entry point.

The [direct example](../examples/orbit_direct_consumer/src/main.rs) adds
`orbital_astro_numerical`. Use `solver_input(&initial, stop)?` for the
Cartesian components and elapsed seconds, then call `Cursor::new` with
your own dynamics, zero origin, settings and stops. Map stage times to
your own clock if needed. Calls may repeat or move backwards. A custom
force can start at the origin and returns raw Cartesian samples.
The [checks](../crates/orbita/tests/propagation.rs) compare a 7000 km
inclined circle at 600 s against analytic motion and production gravity.
Solver tolerances alone give no global error guarantee. Ground replay
keeps its existing arithmetic. To roll back, remove the member, examples
and registrations together.

## Use from another Cargo project

Add a dependency to your own manifest. Substitute the repository URL and
a full commit ID available from that repository.

```toml
[dependencies]
orbital_foundation_rotation = { git = "<repository URL>", rev = "<commit>" }
orbital_attitude_control = { git = "<repository URL>", rev = "<commit>" }
```

[Cargo finds the package by name](https://doc.rust-lang.org/cargo/reference/specifying-dependencies.html#specifying-dependencies-from-git-repositories)
in the checkout. The controller depends on the portable rotation and vehicle libraries. Its
[development dependencies](https://doc.rust-lang.org/cargo/reference/specifying-dependencies.html#development-dependencies)
on the wheel simulator and fixture support stay with its tests. Try the [one-wheel example](../examples/attitude_control_consumer/src/main.rs)
as your `src/main.rs`. It checks the first sample of the [rating fixture](../packages/orbital_attitude/test/fixtures/dynamics_baseline/rated.json)
including the 0.05 N m request, 0.04 N m limit and opposite body reaction.
Run `cargo run` to provision the checkout and commit your application's
`Cargo.lock`. To upgrade, change `rev`, run `cargo update -p orbital_attitude_control`
and review the lock and replay results.

For the [host example](../examples/astro_consumer/src/main.rs), use this
dependency section with the same full revision for each package.

```toml
[dependencies]
orbital_orientation = { git = "<repository URL>", rev = "<commit>" }
orbital_j2 = { git = "<repository URL>", rev = "<commit>" }
orbital_trajectory = { git = "<repository URL>", rev = "<commit>" }
```

- `Days::new` checks the order of daily Earth orientation rows in UTC
  and TAI. The example resolves a synthetic rotation and rejects invalid
  tables. Reuse the borrowed table across queries. See the
  [time conventions](rust_foundations.md#where-precision-changes).
- `era` takes elapsed seconds from J2000 and a UT1 correction in seconds.
  With UT1 supplied directly, use zero correction. The example checks the
  rotation angle in radians and the celestial and polar matrices against
  [ERFA test values](https://github.com/liberfa/erfa/blob/master/src/t_erfa_c.c)
  within ERFA's published tolerances (1e-16 for off-diagonal polar terms,
  1e-12 elsewhere). Supply finite angles in radians and valid pole coordinates.
- Prepare a `Coast` with `J2::prepare` using μ in km³/s², equatorial
  radius in km and dimensionless J₂. The signed scale is evaluated as
  `1.5 * j2 * mu * radius * radius`. `Coast::from_prepared` accepts the
  ground coefficient as `Zonal { km5_s2 }`. RK4 evaluates the combined
  expression even at zero. For adaptive stages, `Gravity` with `zonal: None`
  selects the distinct point-mass expression.
- `State::advance` commits finite steps in km, km/s and seconds. Supply
  `Controls { remaining_s, max_step_s, max_steps }`. A remainder at most
  10⁻¹² s leaves the state unchanged. On `CoastError::StepLimit(progress)`
  resume from the updated state with `progress.remaining_s` and a new
  budget. Subtracting rounded epochs can give a different remainder.
  The example checks a quarter orbit against circular motion within
  1e-8 of orbital radius and speed.
- Replace `geometry` with `foreground(r, sun, DiskRadii { source_km, occulter_km })`.
  Supply body-centred inertial positions in km. Match the returned `Depth`
  on failure. Solar generation treats `Behind` as unobscured, while the
  simulator requires a foreground body. The example checks full sunlight,
  total eclipse and an annular
  eclipse with three quarters of the angular disk visible.

For [static gravity](../examples/gravity_consumer/src/main.rs), add
`orbital_astro_gravity = { git = "<repository URL>", rev = "<commit>" }`
under `[dependencies]`. Run the example with `cargo run --locked --offline`
after provisioning. It checks a synthetic monopole, oblateness and both
order-two terms against derivatives of a Cartesian potential.

- Pass `Field::prepare` a dense triangle of fully normalized geodetic
  [cosine, sine] pairs with positive sectoral phase. Index degree n and
  order m at n(n+1)/2+m. Include every pair through degree D ≤ 360,
  zero both values above the selected order M ≤ D and zero all zonal
  sines. C₀₀ = 1 includes central attraction. Set it to zero for
  perturbations alone. Supply finite coefficients, positive finite μ in
  km³/s² and reference radius in km. The caller supplies all model data.
- Choose `Outputs::Acceleration`, `Partials` or `Both`. The first two
  prepare one table each. A missing table gives `Error::MissingLayout`.
  Share the field across threads and pass body-fixed positions in km.
  Partials include acceleration in km/s² and the symmetric position
  gradient in s⁻². The caller owns orientation and the model's exterior
  validity range. Invalid dimensions, lengths, scales, coefficients,
  singular positions and nonfinite results return typed errors.
- The [packed evaluator](../crates/orbital_astro_gravity/src/packed.rs)
  borrows unaligned native-endian binary64 tables without copying. For
  acceleration use (D+1, M+1), for partials (D+2, M+2). Each order starts
  with the next sectoral multiplier. For each degree from that order up
  to the packed maximum, store two recurrence factors then cosine/sine
  pairs for ax, ay, az and optionally xx, xy, xz, yy, yz. Recover zz
  as −xx−yy. Scale once by μ/R² and μ/R³ respectively after differentiation.
  Dimensions and byte length are checked on every call. The caller must
  ensure the words represent the intended field.

The [fixed-site access example](../examples/access_windows_consumer/README.md)
uses `orbital_events_access` with a J2 coast and a dated SGP4 ephemeris.
It supplies all state, time, rotation and site inputs directly.

For [host attitude simulation](../examples/attitude_simulation_consumer/src/main.rs),
use these dependencies in a separate Cargo project with Rust 1.91 or later.

```toml
[dependencies]
orbital_foundation_rotation = { git = "<repository URL>", rev = "<commit>" }
orbital_attitude_control = { git = "<repository URL>", rev = "<commit>" }
orbital_attitude_wheel_plant = { git = "<repository URL>", rev = "<commit>" }
orbital_attitude_simulation = { git = "<repository URL>", rev = "<commit>" }
```

Copy both files from the example’s `src` directory and run `cargo run --locked --offline`
after provisioning the checkout and lock. It exchanges the same `Quaternion` and `Vector3` values across the controller,
wheel plant and simulator for a driven hold with two coaxial rotors. It also checks a biased passive arc,
a clipped wheel command with a short final hold and ideal tracking.
The [magnetic example](../examples/attitude_simulation_consumer/src/magnetic.rs)
adds a residual dipole in A m² crossed with a field in tesla. It checks
static balance, pendulum energy and inertial impulse, then samples a
centred dipole fixed in inertial axes. The host simulator requires no Erlang installation.

- Supply symmetric locked inertia about the mass centre in kg m², wheel
  axes and allocation rows in body coordinates and a common inertial frame.
  The [sample contract](../packages/orbital_attitude/docs/tick_contract.md#setup)
  defines the allocation, gains, torque curves and clipping rules.
- Supply active scalar-first Hamilton body-to-inertial attitude, body rate
  in rad/s and wheel momenta in N m s. Use continuous seconds throughout.
  Ideal tracking uses perfect simulated state knowledge. References are
  attitude, inertial spatial rate and acceleration in rad/s and rad/s² at
  each tick including the end. The final observation retains the last
  command. Passive motion uses dense output between adaptive steps.
- Provide an [orbit tape](../crates/orbital_attitude_simulation/src/orbit.rs)
  for gravity gradient, drag or solar pressure. Supply elapsed seconds,
  inertial position in km, velocity in km/s, geocentric Sun position in km
  and natural log of density in kg/m³. Include both endpoints.
- `Run::prepare` validates the grid, state, model and orbit before history
  allocation. Size the sink using `Plan::outputs`. `Plan::simulate` delivers
  one node per output epoch, with spatial rate in deg/s and optional
  diagnostics. It checks reference values at consumption. Discard writes
  on any error, including invalid references or geometry, ambiguous sample
  intervals, solver exhaustion, numerical failure or a full sink. The returned
  final body rate is in rad/s. See the [plant equations and limits](../packages/orbital_attitude/DYNAMICS.md).

For the [power loop](#power-loop), add `orbital_mission_analysis_power_loop`
with `orbital_mission_analysis_solar` and the battery libraries below at one revision.

For [regulated battery replay](../examples/battery_consumer/src/main.rs), add
`orbital_mission_analysis_power_balance` and `orbital_mission_analysis_battery_circuit`
at the same revision. See the [call sequence, limits and verification](#regulated-battery-replay).

For [fixed propulsion](#fixed-propulsion), add
`orbital_propulsion_system = { git = "<repository URL>", rev = "<commit>" }`.
The library re-exports the body vector used by the [example](../examples/propulsion_consumer/src/main.rs).

For [lumped energy](../examples/energy_consumer/src/main.rs), add
`orbital_resources_energy = { git = "<repository URL>", rev = "<commit>" }`.
Supply initial and maximum Wh and ordered signed Wh deltas to `trace`.

For [shared site demand](#shared-site-demand), add
`orbital_mission_analysis_scheduling = { git = "<repository URL>", rev = "<commit>" }`.
The [example](../examples/shared_demand_consumer/src/main.rs) has no other dependencies.

For [mission recorder replay](#mission-recorder-timeline), add
`orbital_mission_analysis_timeline = { git = "<repository URL>", rev = "<commit>" }`.
The [example](../examples/timeline_consumer/src/main.rs) also uses
`orbital_data_storage_ledger` at the same revision for independent FIFO attribution.

For [recorder histories](../examples/data_storage_consumer/src/main.rs), add
`orbital_data_storage_recorder = { git = "<repository URL>", rev = "<commit>" }`.
Pass chronological constant-rate intervals and an output slice to `intervals`.
On error, `StepError.index` gives the number of valid output slots.
For an activity trace, start `RecorderMb` in decimal MB and pass production and
offered service in bits to `advance`. The caller selects required playback in
place of contact service whenever it owns the read port.

For FIFO playback in the same example, add
`orbital_data_storage_ledger = { git = "<repository URL>", rev = "<commit>" }`.
Supply lots and rows to `replay` for one asset or `budget` for a fleet.
Source and contact indices specify the order of sums. Use `order: None`
for input order throughout. The host ledger depends only on the portable
recorder in the same package.

For [SGP4](../examples/sgp4_consumer/src/main.rs), add
`orbital_sgp4_model = { git = "<repository URL>", rev = "<commit>" }`
under `[dependencies]`. After provisioning, run `cargo run --locked --offline`.
The example converts the TLE values for 00005 and 08195 and checks the
published TEME vectors at 4320 and 2880 minutes within 1e-8 km and 1e-9 km/s
per component. See the [ground verification sources](../packages/orbital_sgp4/README.md#reference-and-verification).

- Give `Model::new` Earth-centered mean elements, a gravity model (WGS-72,
  WGS-72 old or WGS-84) and improved or AFSPC mode. Published checks use
  WGS-72 improved. Add the UTC Julian day and fraction before subtracting
  2433281.5. Supply B* in inverse Earth radii, eccentricity in [0, 1),
  inclination in [0, π], other angles in [0, 2π] radians and positive Kozai
  mean motion in rad/min. Validate these ranges at input. Preparation rejects
  nonfinite inputs, recovered mean motion or sidereal angle.
- `epoch_status()` retains any Vallado error at epoch. Other queries may
  succeed. Call `propagate` with UTC minutes from epoch (86,400 s/day) for
  TEME of date position in km followed by velocity in km/s. Errors distinguish
  the five Vallado conditions, nonfinite output and offsets outside the
  finite ±2,000,000 minute range. The limit bounds computation. Accuracy depends on the elements and their age.
- Share a model across threads. A cursor per independent grid reuses complete
  720-minute resonance steps. Fractional tails never advance the recurrence.
  A sign change or move inside the cached step restarts it at epoch.

The [transfer injection example](../examples/maneuver_targeting_consumer/README.md)
drives the [host corrector](#maneuver-targeting) from a labelled estimate.

The [downlink example](../examples/link_pass_consumer/README.md) calls
`orbital_link_pass::solve` from a J2 coast and a declared radio. It uses
`orbital_foundation_rotation` for antenna axes, `orbital_orientation` for
Earth rotation and `orbital_data_storage_recorder` after assignment.
`solve_sampled` accepts a custom masked RF provider. See the
[ground comparison](#fixed-clock-downlink-service).

Run `tools/check_rust_consumers` for offline path dependencies or
`tools/check_rust_consumers --git` for committed HEAD in a full checkout.
The [helper](../tools/check_rust_consumers) builds separate temporary projects
and locks with one fresh cache. Git mode provisions it from a local file URL
using the Git CLI. Both modes check each locked offline tree and run all registered
examples. The [mission planning application](../examples/mission_planning/README.md)
also runs its regression tests in both modes. It imports ten libraries directly and resolves fifteen
to evaluate three collection opportunities and five input cases. The [contention example](../examples/contact_contention_consumer/src/main.rs)
uses both contention and capacity. The [candidate ranking example](../examples/candidate_ranking_consumer/src/main.rs)
needs only `orbital_optimization_ranking`. The [station packing example](../examples/contact_capacity_consumer/src/main.rs)
uses only the contact capacity library. The [agility example](../examples/attitude_agility_consumer/src/main.rs)
resolves agility, vehicle and rotation. The [wheel envelope example](../examples/attitude_envelope_consumer/src/main.rs) adds the host envelope library. The [slew example](../examples/attitude_slew_consumer/README.md) adds the fixed-axis planner, portable controller and host simulation with its orbit dependencies. The FIFO example resolves the ledger and its portable recorder.
The [recorded navigation example](../examples/navigation_replay_consumer/README.md)
resolves the minute navigator and the estimate tag. It checks a trusted restart,
rejected fixes and inclusive expiry against a versioned trace.
The SGP4 example resolves only the model. The controller
example resolves only the controller. The host
example resolves only its three astronomy libraries. The gravity example
resolves only the gravity library. The simulation example resolves the simulator,
controller, vehicle, wheel plant, rotation, trajectory, orientation and J2. None needs Mix,
Erlang, Rustler, a registry cache or a remote push.

### Rust errors

Use the typed variants for decisions and `Display` for diagnostics. The
[recorder example](../examples/data_storage_consumer/src/main.rs) propagates a
failed interval with `?` and recovers its cause through `Error::source`.
The [access example](../examples/access_windows_consumer/src/main.rs) does
the same for an orbit query outside its span. Portable errors implement
`core::error::Error` without allocation.

Step and interval indices are zero-based. Generic solver errors always
display the solver's context. They implement `Error` when the provider errors
implement `Error + 'static`. A provider using `()` gets a diagnostic without
a typed source. See the
[link example](../examples/link_pass_consumer/src/main.rs) for a provider
whose original error can be recovered by downcasting.

## Navigation to maneuver replay

The [standalone application](../examples/navigation_maneuver_consumer/README.md)
replays recorded Earth J2000 fixes through the portable minute navigator.
A caller checks the recorded source, quality and inclusive expiry before
requesting host targeting. The impulse goes through the host budget at
the actual remaining mass. A separate evaluator checks the orbit, uncertainty
and protected reserve. No covariance threshold admits a maneuver.

The [ground check](../packages/orbital_dynamics/test/navigation_maneuver_test.exs)
starts from the same observations using GNSS and the general filter.
It compares solver trials, plan identity and charged rows across local
and swapped loopback execution. A lost result requires explicit whole-job
retry. The simulated caller supplies the freshness rule and provenance.
The public solver takes a scenario without an estimate validity contract.

## Prepared estimation measurements

The [host library](../crates/orbital_estimation_measurement/src/lib.rs) takes
prepared observations and Cartesian states. Its only dependency is the
Astro kinematic transform. The [external caller](../examples/estimation_measurement_consumer/README.md)
replays an ordered fit arc from [recorded inputs](../packages/orbital_estimation/test/fixtures/measurement_arc.md).
A disabled or dynamically invalid row leaves later rows eligible. The first
structural or arithmetic failure returns its zero-based input index.
The application supplies observations, biases, periods and the state table.
It can pass both endpoint blocks on to a fit without reinterpreting epochs.

[GNSS](../packages/orbital_estimation/lib/orbital/estimation/gnss.ex) batches
frame changes through the [Estimation binding](../packages/orbital_estimation/native/estimation/src/measurement.rs).
[Station](../packages/orbital_estimation/lib/orbital/estimation/station.ex)
sends one whole observation, including both endpoints of an integrated
rate. A fixed-point solve has ten iterations per leg. Each converged event
contributes its implicit time derivative. Station access searches use
instantaneous geometry and cannot supply those derivatives.

See [ground coverage](../packages/orbital_estimation/README.md#prepared-measurements)
for the retained models and frame correction. Keep the portable navigation
witness separate. For rollback restore the two ground routes and shared
binding together before removing the library, example and discovery entries.
The independent frame-origin correction can remain in the ground code.

## Batch orbit fitting

[Estimation.estimate](../packages/orbital_estimation/lib/orbital/estimation.ex)
uses a [host iteration](../crates/orbital_estimation_fit/src/lib.rs) through
the shared [Estimation adapter](../packages/orbital_estimation/native/estimation/src/fit.rs).
Rust 1.91 suffices. The library has no dependencies. The [standalone example](../examples/estimation_fit_consumer/README.md)
composes it with prepared measurements. Both [recorded iterations](../packages/orbital_estimation/test/fixtures/fit_arc.md)
and the measurement arc select Cargo and Estimation.

Use `run` for a prepared arc. For callbacks, start with `Iteration::begin`,
pass each evaluation to `push` and call `finish` only after the complete
arc succeeds. Each trial supplies the previous accepted indices, cost,
normalized correction and consecutive increases. Prior rows enter first.
The fit retains the signed diagonal of each 64-row Householder reduction
and rotates the tail with Givens. The sequential filter uses a different
factorization. Compare the [frozen ground path](../packages/orbital_estimation/test/support/frozen_fit.ex)
with the [independent GLS](../packages/orbital_estimation/test/linear_reference_test.exs)
and [Orekit fit](../packages/orbital_estimation/test/orekit_test.exs).

OTP prepares noise factors and propagation requests, runs model callbacks,
wraps residuals and publishes the [labelled result](../packages/orbital_estimation/README.md#batch-result-and-replay).
A local immutable continuation preserves callback order. Workers rerun
a pinned input after loss. For rollback restore the Elixir linearization
and iteration loop together before removing the fit adapter, member,
example and registrations. Keep the filter and measurement routes.

## Ground filter updates

[Filter.run](../packages/orbital_estimation/lib/orbital/estimation/filter.ex)
calls [host Estimation](../crates/orbital_estimation_filter/src/lib.rs)
once per valid enabled observation through the
[shared binding](../packages/orbital_estimation/native/estimation/src/filter.rs).
Mix builds the dirty CPU adapter with Rust 1.91 or newer. Changes to the
library and shared fixture select Cargo and Estimation. The adapter selects
Estimation. The library has no dependencies.

For state root L, projected columns P and noise root N, triangularize
`[[N, P], [0, L]]` by Householder QR of its transpose. The design entry
computes P = H L. Sigma callers supply P and dense noise including curvature.
The innovation block whitens the wrapped residual. The lower-left block
maps it to the state correction. A strict squared-distance excess leaves
the original prior intact. Both outcomes include diagnostic covariance
and optional original-axis results. Zero posterior pivots are legal.
A zero innovation pivot or overflowing arithmetic gives
`{:error, :numerical_overflow}` from the filter. The original unscaled
norm, reflector signs, signed zero and left-to-right sums are deliberate.

The [standalone example](../examples/estimation_filter_consumer/README.md)
replays prepared observations with explicit priors. A replay index is
zero-based. No transition is inferred. Ground callbacks, including those
at a shared epoch, see each preceding correction. OTP retains scheduling,
history, ingestion, report assembly and retry. The
[peer test](../packages/orbital_estimation_study/test/filter_workers_test.exs)
swaps two loopback workers, loses one result after computation and repeats
that job on the survivor. Compare direct results, all emitted files and
solution digests exactly on matching builds. Outputs may already have
been written when delivery fails. This check uses separate destinations
and provides no checkpoint or multi-host guarantee.

The frozen algebra tests parity. The independent scalar information sum,
[conditioning tests](../packages/orbital_estimation/test/filter_consistency_test.exs)
and [Orekit arcs](../packages/orbital_estimation/test/filter_reference_test.exs)
test the numerical model. To roll back, restore the Elixir algebra and
observation projection together, remove the Mix compiler and adapter if
unused, then remove the member, example and selection entries together.
No artifact conversion is needed.

## Crate inventory

Linked library rows point to reusable entry points under `crates/`.
All other directories are relative to `packages/orbital_<owner>/native/` except
`dev/` paths, relative to the package. Local dependencies use short names.
Rust versions are declared minima. A dash means none declared.
The release profile is Cargo's default unless marked **thin** (thin LTO, one
codegen unit) or **target** (fat LTO, one codegen unit, abort on panic).

| Owner | Directory | Class or build | Rust | Profile | Local dependencies |
| --- | --- | --- | --- | --- | --- |
| foundation | [orbital_foundation_rotation](../crates/orbital_foundation_rotation/src/lib.rs) | Portable | 1.91 | default | — |
| foundation | [neurri](../crates/neurri/src/lib.rs) | Portable | 1.91 | default | — |
| foundation | [ardatz](../crates/ardatz/src/lib.rs) | Portable | 1.91 | default | neurri, denbora, foundation/rotation |
| foundation | [denbora](../crates/denbora/src/lib.rs) | Portable | 1.91 | default | — |
| foundation | [orbital_foundation_estimate_tag](../crates/orbital_foundation_estimate_tag/src/lib.rs) | Portable | 1.91 | default | — |
| resources | [orbital_resources_shadow_observation](../crates/orbital_resources_shadow_observation/src/lib.rs) | Portable | 1.91 | default (test opt-level 2) | foundation/estimate_tag |
| mission_analysis | [orbital_mission_analysis_power_balance](../crates/orbital_mission_analysis_power_balance/src/lib.rs) | Portable | 1.91 | default | — |
| propulsion | [orbital_propulsion_system](../crates/orbital_propulsion_system/src/lib.rs) | Portable | 1.91 | default | foundation/rotation |
| resources | [orbital_resources_projection](../crates/orbital_resources_projection/src/lib.rs) | Portable | 1.91 | default | data_storage_recorder |
| resources | [orbital_resources_energy](../crates/orbital_resources_energy/src/lib.rs) | Portable | 1.91 | default | — |
| data_storage | [orbital_data_storage_ledger](../crates/orbital_data_storage_ledger/src/lib.rs) | Host | 1.91 | default | data_storage_recorder |
| data_storage | [orbital_data_storage_recorder](../crates/orbital_data_storage_recorder/src/lib.rs) | Portable | 1.91 | default | — |
| mission_analysis | [orbital_mission_analysis_scheduling](../crates/orbital_mission_analysis_scheduling/src/lib.rs) | Host | 1.91 | default | — |
| mission_analysis | [orbital_mission_analysis_timeline](../crates/orbital_mission_analysis_timeline/src/lib.rs) | Host | 1.91 | default | data_storage_recorder |
| estimation | [orbital_estimation_measurement](../crates/orbital_estimation_measurement/src/lib.rs) | Host | 1.91 | default | orientation |
| estimation | [orbital_estimation_fit](../crates/orbital_estimation_fit/src/lib.rs) | Host | 1.91 | default | — |
| estimation | [orbital_estimation_filter](../crates/orbital_estimation_filter/src/lib.rs) | Host | 1.91 | default | — |
| estimation | [orbital_estimation_navigation](../crates/orbital_estimation_navigation/src/lib.rs) | Portable | 1.91 | default | foundation/estimate_tag |
| attitude | [orbital_attitude_vehicle](../crates/orbital_attitude_vehicle/src/lib.rs) | Portable | 1.91 | default | foundation/rotation |
| attitude | [orbital_attitude_agility](../crates/orbital_attitude_agility/src/lib.rs) | Portable | 1.91 | default | vehicle, foundation/rotation |
| attitude | [orbital_attitude_wheel_plant](../crates/orbital_attitude_wheel_plant/src/lib.rs) | Portable | 1.91 | default | foundation/rotation |
| attitude | [orbital_attitude_test_support](../crates/orbital_attitude_test_support/src/lib.rs) | Support | 1.91 | default | — |
| attitude | [orbital_attitude_control](../crates/orbital_attitude_control/src/lib.rs) | Portable | 1.91 | default | vehicle, wheel_plant (dev), test_support (dev), foundation/rotation |
| astro | [orbital_orientation](../crates/orbital_orientation/src/lib.rs) | Host | 1.86 | default | — |
| astro | [orbital_astro_numerical](../crates/orbital_astro_numerical/src/lib.rs) | Host | 1.91 | default | j2, trajectory |
| astro | [orbital_j2](../crates/orbital_j2/src/lib.rs) | Host | 1.91 | default | — |
| astro | [orbital_trajectory](../crates/orbital_trajectory/src/lib.rs) | Host | 1.91 | default | orientation, j2 |
| astro | [orbital_astro_forces](../crates/orbital_astro_forces/src/lib.rs) | Host | 1.91 | default | astro_numerical, astro_ephemeris, astro_surface_forces, trajectory |
| astro | [orbital_astro_ephemeris](../crates/orbital_astro_ephemeris/src/lib.rs) | Host | 1.91 | default | trajectory |
| astro | [orbital_astro_surface_forces](../crates/orbital_astro_surface_forces/src/lib.rs) | Host | 1.91 | default | trajectory |
| astro | [orbita](../crates/orbita/src/lib.rs) | Host | 1.91 | default | ardatz, denbora, neurri, grabitate, astro_numerical |
| astro | [grabitate](../crates/grabitate/src/lib.rs) | Host | 1.91 | default | neurri |
| astro | [orbital_astro_gravity](../crates/orbital_astro_gravity/src/lib.rs) | Host | 1.91 | default | — |
| attitude | [orbital_attitude_envelope](../crates/orbital_attitude_envelope/src/lib.rs) | Host | 1.91 | default | vehicle, agility, foundation/rotation |
| attitude | [orbital_attitude_articulation](../crates/orbital_attitude_articulation/src/lib.rs) | Host | 1.91 | default | foundation/rotation |
| attitude | [orbital_attitude_phase](../crates/orbital_attitude_phase/src/lib.rs) | Host | 1.91 | default | — |
| attitude | [orbital_attitude_slew](../crates/orbital_attitude_slew/src/lib.rs) | Host | 1.91 | default | vehicle, agility, envelope, foundation/rotation, control (dev) |
| attitude | [orbital_attitude_simulation](../crates/orbital_attitude_simulation/src/lib.rs) | Host | 1.91 | default | vehicle, control, astro/trajectory, foundation/rotation, test_support (dev) |
| maneuver_design | [orbital_maneuver_design_budget](../crates/orbital_maneuver_design_budget/src/lib.rs) | Host | 1.91 | default | propulsion/system |
| maneuver_design | [orbital_maneuver_design_targeting](../crates/orbital_maneuver_design_targeting/src/lib.rs) | Host | 1.91 | default | none |
| link | [orbital_link_pass](../crates/orbital_link_pass/src/lib.rs) | Host | 1.91 | default | foundation/rotation |
| contacts | [orbital_contacts_network](../crates/orbital_contacts_network/src/lib.rs) | Host | 1.91 | default | — |
| contacts | [orbital_contacts_contention](../crates/orbital_contacts_contention/src/lib.rs) | Host | 1.91 | default | — |
| contacts | [orbital_contacts_capacity](../crates/orbital_contacts_capacity/src/lib.rs) | Host | 1.91 | default | — |
| sgp4 | [orbital_sgp4_ephemeris](../crates/orbital_sgp4_ephemeris/src/lib.rs) | Host | 1.91 | default | sgp4_model, astro/trajectory, astro/orientation |
| sgp4 | [orbital_sgp4_model](../crates/orbital_sgp4_model/src/lib.rs) | Host | 1.86 | default | — |
| mission_analysis | [orbital_mission_analysis_solar](../crates/orbital_mission_analysis_solar/src/lib.rs) | Host | 1.91 | default | astro/trajectory, attitude/phase |
| optimization | [orbital_optimization_ranking](../crates/orbital_optimization_ranking/src/lib.rs) | Host | 1.91 | default | — |
| optimization | [orbital_optimization_search](../crates/orbital_optimization_search/src/lib.rs) | Host | 1.91 | default | — |
| replanning | [orbital_replanning_repair](../crates/orbital_replanning_repair/src/lib.rs) | Host | 1.91 | default | campaign_strategy |
| campaign | [orbital_campaign_strategy](../crates/orbital_campaign_strategy/src/lib.rs) | Host | 1.91 | default | — |
| campaign | [orbital_campaign_feasibility](../crates/orbital_campaign_feasibility/src/lib.rs) | Host | 1.91 | default | data_storage_recorder |
| events | [orbital_events_access](../crates/orbital_events_access/src/lib.rs) | Host | 1.91 | default | astro/orientation, astro/trajectory |
| mission_analysis | [orbital_mission_analysis_thermal](../crates/orbital_mission_analysis_thermal/src/lib.rs) | Host | 1.91 | default | — |
| mission_analysis | [orbital_mission_analysis_mesh](../crates/orbital_mission_analysis_mesh/src/lib.rs) | Host | 1.91 | default | none |
| mission_analysis | [orbital_mission_analysis_hold](../crates/orbital_mission_analysis_hold/src/lib.rs) | Host | 1.91 | default | mesh, trajectory |
| reflector | [orbital_reflector_illumination](../crates/orbital_reflector_illumination/src/lib.rs) | Host | 1.91 | default | trajectory |
| mission_analysis | [orbital_mission_analysis_articulated](../crates/orbital_mission_analysis_articulated/src/lib.rs) | Host | 1.91 | default | attitude/articulation, attitude/phase, solar, power_loop, power_balance, mesh, astro/trajectory |
| mission_analysis | [orbital_mission_analysis_electrothermal](../crates/orbital_mission_analysis_electrothermal/src/lib.rs) | Host | 1.91 | default | power_loop, thermal, mesh, solar, power_balance, battery_circuit, attitude/phase, astro/trajectory |
| mission_analysis | [orbital_mission_analysis_power_loop](../crates/orbital_mission_analysis_power_loop/src/lib.rs) | Host | 1.91 | default | mission_analysis_solar, power_balance, battery_circuit, mesh |
| mission_analysis | [orbital_mission_analysis_battery_circuit](../crates/orbital_mission_analysis_battery_circuit/src/lib.rs) | Host | 1.91 | default | — |
| bench | observation | Harness member | 1.91 | default | attitude/control, attitude/wheel_plant, estimation/navigation, foundation/estimate_tag, resources/shadow_observation, foundation/rotation |
| attitude | control_target | Harness | — | target | control, foundation/rotation (build and runtime), test_support (build) |
| attitude | dynamics | Mix | 1.91 | thin | agility, envelope, simulation, slew, foundation/rotation |
| astro | numerical | Mix | 1.91 | thin | astro_numerical, astro_forces, astro_ephemeris, astro_surface_forces, trajectory, ephemeris_wire |
| astro | earth_orientation | Mix | 1.86 | thin | orientation, orientation_wire |
| astro | orientation_wire | Adapter library | 1.86 | default | orientation |
| astro | trajectory_nif | Rustler library | 1.91 | default | trajectory, orientation_wire |
| astro | ephemeris | Mix | 1.91 | thin | astro_ephemeris, ephemeris_wire |
| astro | ephemeris_wire | Rustler library | 1.91 | default | astro_ephemeris |
| astro | surface_forces | Mix | 1.91 | default | astro_surface_forces |
| astro | gravity_field | Optional | 1.91 | default | astro_gravity |
| astro | j2_batch | Optional | 1.91 | default | j2 |
| astro | msis | Optional | 1.91 | default | — |
| astro | ocean_loading | Optional | 1.91 | default | — |
| bench | dev/variational_rhs | Dev NIF | — | default | — |
| conjunction | pc3d | Mix | 1.86 | thin | — |
| contacts | contention | Mix | 1.91 | default | contacts_contention |
| replanning | repair | Mix | 1.91 | default | replanning_repair |
| campaign | strategy | Mix | 1.91 | default | campaign_strategy |
| campaign | feasibility | Mix | 1.91 | default | campaign_feasibility |
| optimization | ranking | Mix | 1.91 | default | optimization_ranking |
| optimization | search | Mix | 1.91 | default | optimization_search |
| estimation | estimation | Mix | 1.91 | default | estimation_filter, estimation_measurement, estimation_fit |
| contacts | capacity | Mix | 1.91 | default | contacts_capacity |
| contacts | network | Mix | 1.91 | default | contacts_network |
| coverage | coverage | Optional | 1.91 | default | astro/trajectory |
| propulsion | propulsion | Mix | 1.91 | thin | propulsion_system |
| resources | resources | Mix | 1.91 | thin | resources_energy, resources_projection |
| data_storage | recorder | Mix | 1.91 | thin | data_storage_recorder, data_storage_ledger |
| events | access | Mix | 1.91 | default | events/access, astro/orientation_wire |
| events | crosslink | Mix | 1.91 | default | — |
| link | dev/wave_optics | Dev experiment | 1.91 | default (test opt-level 2) | — |
| link | pass_capacity | Mix | 1.91 | default | link_pass |
| link | optical | Mix | 1.91 | default | — |
| maneuver_design | maneuver_design | Mix | 1.91 | default | maneuver_design_budget, maneuver_design_targeting |
| mission_analysis | scheduling | Mix | 1.91 | thin | mission_analysis_scheduling |
| mission_analysis | timeline | Mix | 1.91 | thin | mission_analysis_timeline |
| mission_analysis | solar | Mix | 1.91 | default | mission_analysis_solar |
| mission_analysis | thermal | Mix | 1.91 | thin | mission_analysis_thermal |
| mission_analysis | battery | Mix | 1.91 | thin | power_balance, battery_circuit |
| mission_analysis | platform | Optional | 1.91 | default | astro/trajectory, astro/trajectory_nif, mission_analysis_solar, mission_analysis_thermal, power_balance, battery_circuit, power_loop, mesh, hold, attitude/phase, electrothermal, attitude/articulation, articulated |
| radiation | radiation | Mix | 1.86 | thin | — |
| reflector | illumination | Optional | 1.91 | default | astro/trajectory, astro/trajectory_nif, reflector_illumination |
| sgp4 | sgp4 | Mix | 1.86 | thin | sgp4_model |

Only members use the root lock and root `target/`. Every excluded crate
commits a sibling lock for direct builds. A path dependency uses the invoking
root's lock, profile and output directory. Changing a dependency can require
updating several locks. Check each consumer with `cargo build --locked --release
--manifest-path PATH` after provisioning its dependencies.

- Mix compilers use [the NIF helper](../tools/build_rust_nif) with a distinct
  `_build/cargo/<directory>` per build root, or `$MIX_BUILD_PATH/cargo/<directory>`
  under an explicit override. They install changed bytes under the app's
  `priv/`. Each compiler cleans only its own Cargo directory. Each BEAM worker
  still loads its local adapter. In an earlier dynamics and coverage trial,
  separate directories took 9.746 s clean versus 9.675 s shared. Both took
  0.065 s warm, so sharing offered no warm benefit.
- Optional Rustler kernels use their own `build` script and local `target/release`.
  The Rustler library builds in the caller's tree or local
  `target/` when invoked directly. Dev experiments use local `target/`.
  Mix does not clean these outputs.
- The harness emits a Thumb linker script and has a target-only entry point.
  Keeping its release profile separate preserves host workspace commands.
  The full trial uses the attitude package's `_build/cargo/target-trial`.
  [Cargo profiles](https://doc.rust-lang.org/cargo/reference/profiles.html)
  are owned by the invoking workspace root.

## Selection and expansion

`tools/test --jobs 1` and `tools/gate --affected` follow reviewed paths in
[TestPlan](../tools/orbital_workspace_tools/lib/orbital/workspace/test_plan.ex)
from a changed member to its consumers. They select Cargo, Mix entry points
(control, wheel plant, navigation, shadow observation and bench replay), downstream adapters and the
Mix dependents of selected packages. For example, an estimate tag edit reaches
estimation and resources without expanding all of foundation. Root Cargo
files select all entry points. External replay inputs retain their supplying
package. Naming any member owner, including foundation, selects Cargo and
the usual Mix closure. Arguments after `--` go only to Mix.
A rotation edit reaches control, the wheel plant, simulation, the observation
harness, both attitude adapters and downlink service. It selects attitude, bench and link without
expanding unrelated foundation consumers.
Orientation, trajectory and J2 changes also select the Events access library and adapter.
An orientation or J2 edit follows trajectory to dynamics, coverage, platform
and illumination, as well as the direct Astro callers. A trajectory_nif
edit reaches platform and illumination without selecting Cargo. An orientation_wire
edit reaches these adapters plus earth_orientation and access. Both root
Cargo files conservatively select the full consumer set.
The Cargo unit runs [workspace tests and all path consumers](../tools/test_rust).
This includes the orientation, J2 and disk tests previously outside the
workspace. Edits to any external example also select that unit.

Search and ranking library changes select Cargo and Optimization through their
adapters, reaching Campaign and Review. Adapter changes select the Mix side.
The external search and ranking examples select Cargo. The feasibility library selects
Cargo, Campaign and its dependents. Its adapter selects the Mix side and
the [feasibility example](../examples/campaign_feasibility_consumer/README.md)
selects Cargo.

The contention library selects Cargo and Contacts through the contention adapter.
The station packing library and its [shared cases](../packages/orbital_contacts/test/fixtures/capacity.txt)
select Cargo and Contacts through the capacity adapter. Adapter source edits
select Contacts. Its separate network solver has no dependency on the library.

A mission timeline edit or its [shared cases](../packages/orbital_mission_analysis/test/fixtures/timeline.txt) selects Cargo, mission analysis through its timeline binding and its dependents.

A thermal library edit or its [frozen rows](../packages/orbital_mission_analysis/test/fixtures/thermal_network.txt)
selects Cargo and Mission Analysis through both resource and platform adapters.
The host member has no dependencies. Both paths stay within Mission Analysis.

A recorder edit or its shared flow table selects Cargo, the data storage adapter
and downstream packages including mission analysis and resources. Campaign
feasibility also uses the recorder directly for conversion from supported bits
to decimal MB. Its Mix dependency path runs through Campaign Evidence,
Contacts and Resources to Data Storage.
An SGP4 model edit selects Cargo and the owning Mix package through its
adapter. Adapter source edits stay on the Mix side. Changes to either
adapter notice also select Cargo because the consumer check compares both
copies against the host crate.

A static gravity edit selects Cargo and Astro through the optional adapter.
The [shared binary64 results](../packages/orbital_astro/test/fixtures/gravity/static.txt)
also select both. The [spot and scalar potential references](../packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/README.md)
add evidence as their supplier. Adapter-only edits stay on the Mix side.

Keep shared inputs with their suppliers. Simulation and control tests and the Thumb build read
attitude's `test/fixtures/dynamics_baseline`. The two test suites use dev dependencies for the
independent rotation oracle, fixture JSON and acquisition tape decoder. Each
suite builds its own model. The private control target also uses the decoder
at build time. Its build script includes the controller's typed test fixtures
and its replay includes the closed-loop policy and reader. These private
runner paths keep control types out of shared support and avoid a cycle
through the controller's dev dependencies.
Navigation tests include the sequential PV reference under evidence. Navigation's
Taylor generator, the bench recorder and the Dynamics provenance test read
estimation's `test/fixtures/full_force_pv.csv`. That file selects Cargo, Estimation,
Bench and Dynamics. The navigation example selects Cargo and Dynamics.
The [Dynamics witness](../packages/orbital_dynamics/test/navigation_replay_test.exs)
checks the public ground filter with matched minute equations, then replays
whole arcs on two loopback workers with an explicit retry.
Shadow tests include the resources replay under `test/fixtures/shadow_observation`.
The [standalone continuity example](../examples/shadow_continuity_consumer/README.md)
uses those same records and hand histories to check simulated commit, restart
and reconnection without a bench or BEAM. Its TestPlan owners are Cargo and Resources.
Register each external fixture and its readers in TestPlan. The target's build
and runtime edges already cover its control sources.

Both [navigation](../packages/orbital_estimation/docs/navigation_contract.md)
and [shadow observation](../packages/orbital_resources/docs/shadow_decision_contract.md)
use the integer-only [estimate tag](../packages/orbital_foundation/README.md#portable-estimate-tag).
Foundation owns time and state and is below both packages. Neither consumer
may depend on the other. Neither has a Mix compiler. Resources tests invoke
the host replay binary. Navigation tests read the sequential PV reference
and local fixtures and require a correctly rounded host square root.

The [observation experiment](../packages/orbital_bench/dev/observation.md) belongs
in dev-only bench. Its existing Mix closure reaches attitude, estimation and
foundation directly and resources through studies. Estimation study cannot
reach attitude. The recorder has no dependencies. Portable paths stay within the reviewed layers.
The host recorder and controller tests use the four-wheel plant. Its fixed arrays and
caller-supplied square root require no allocator. Plant edits select the full
portable tests and both attitude and bench through the entry points. The no_std
caller takes explicit messages and a host-supplied square root. Recording,
file access and the packet port stay in host code. No Mix compiler is added.

Run `tools/test --jobs 1 tools` for the [audit](../tools/orbital_workspace_tools/test/orbital/workspace/cargo_test.exs).
Manifest, lock and member library root changes select it automatically.
The audit compares Cargo metadata for every dependency kind and target
against the reviewed members and directed path pairs, including paths
between excluded callers and into members. Each cross-package path must satisfy
both the registry and Mix reachability. Declare each dependency kind separately, including
the build and runtime edges to control and rotation. Reject cycles and stale entries. Members may
depend only on other members via reviewed unconditional paths without features.
The controller uses the wheel plant only in development. Slew likewise uses
control only in its tests and documentation examples. A change
to a normal dependency requires separate review. Registry, Git, Rustler,
optional, target-specific and build dependencies are excluded from members.

The [member inventory](../crates/members) contains one whitespace-separated
row per member in the order `class owner rust-min directory`. TestPlan
compiles it into the owner map. The audit checks names, minima and membership
against Cargo metadata and checks the [Thumb helper](../tools/check_portable_targets)
selection against the classified libraries. Run it with `--list` to inspect
the selection. Inventory and helper edits select Cargo and the audit.
Review owner changes against the Mix layers, affected consumers and named
test selection. Review any loss of Thumb coverage when changing class.
Add a selection test for each new TestPlan entry point.

| Class | Allowed member dependencies, including tests | Library checks |
| --- | --- | --- |
| portable | portable, support (dev only) | Host and Thumb, unconditional `#![no_std]` |
| host | portable or host, support (dev only) | Host only, std allowed |
| support | none | Host and Thumb, unconditional `#![no_std]`, compile only on Thumb |
| harness | portable | Host and Thumb, unconditional `#![no_std]` |

The dependency-free support library uses `alloc` for host fixture parsing.
Only the private control target can take it as a build dependency. No runtime
graph may use it. No crate may depend on a harness. The observation recorder and other host
binaries and tests may use std. Build scripts and procedural macros stay
outside the workspace. Pinned CI compiles each promised library for
`thumbv7em-none-eabihf`. The ordinary host gate requires no target install.

Host calculations preserve the ground operation order, separate sine and
cosine, `powf` and inverse trig calls. [Rust floating-point math](https://doc.rust-lang.org/std/primitive.f64.html)
specifies correctly rounded square root but leaves transcendental precision
unspecified. Verify exact agreement with BEAM on matching builds and math
libraries. Use declared tolerances across profiles and require identical
discrete outcomes. Host tests provide no embedded evidence.

Use one workspace and lock at the repository root. Create the primary
package at `crates/<family>/Cargo.toml` with `src/lib.rs`. Add a real
companion only when needed, at `crates/<family>/<family>-<component>/`.
Avoid nested workspaces and placeholder facades. Import the time library
as `denbora`. A hypothetical companion `denbora-utc` would import as
`denbora_utc`. This example implies no publication plans.

For projects using the initial foundation names, update the dependency key,
local path and Rust imports together. Both packages remain unpublished.

| Previous path | Current path | Dependency and import |
| --- | --- | --- |
| `crates/orbital_foundation_neurri` | `crates/neurri` | `neurri` |
| `crates/orbital_foundation_denbora` | `crates/denbora` | `denbora` |

Match the Cargo package name to the directory basename. Use one lowercase
ASCII word for the family and hyphen-separated descriptive English words
for components. Each word starts with a letter and may contain digits.
Reserve `orbital`, Rust keywords and the system names `core`, `alloc`,
`std`, `proc_macro` and `test`. Names must be unique across the repository
after lowercasing and replacing hyphens with underscores. Keep the default
library import name. Record each Mix owner independently in the inventory.
A companion may have a different owner.

New and reorganized packages omit `orbital_`. Only the frozen legacy
exemptions in CargoTest may keep that prefix. Remove the exemption when
moving a package. Preserve unmoved paths, including the host libraries
`orbital_orientation`, `orbital_j2` and `orbital_trajectory` owned by
`orbital_astro`. Before any moves, the layout tooling can be reverted alone.
After moves, revert dependent callers and moves in reverse order first,
restoring the old paths, exemptions, inventory and lock together.

List the member explicitly in the root manifest and document its path edges and
layer review. Keep Rustler, hardware, clocks, mutable global state, scheduling and
worker pools outside. Require locked offline host builds and tests at its declared
minimum, the pinned lint and documentation checks, and compatible root profiles.
State the numerical profile, review implementations of non-basic math functions
and demonstrate the promised [reproducibility](feature_set/shared_rust_and_flight.md#numerical-identity).
Update members, exclusions, the root lock, this table, the member inventory,
reviewed paths, entry points and external inputs, and selection
tests together. Remove the member's obsolete lock. Recheck all independent
consumer locks, exact fixtures, build costs and clean isolation.

### Remaining native roots

The [engineering inventory](feature_set/engineering_inventory.md) identifies Elixir
ports and overlapping package-local Rust by domain. The table below records
existing extraction constraints. Keep bindings and experiments in their current
build roots while moving reusable calculations into workspace libraries. Before extraction,
verify data provenance and redistribution rights, the declared toolchain
floor, independent fixtures, build isolation and measured benefit. Dependence
on a third-party crate needs separate approval for workspace admission.

| Owner and root | Candidate consumer and benefit | Decision and condition for revisiting |
| --- | --- | --- |
| astro / earth_orientation, orientation_wire, j2_batch, trajectory_nif | Ground callers reuse rotations, coasts and timelines | Retain binary decoding, batching and resource lifetimes locally. Revisit only for shared computations beyond those libraries. |
| astro / gravity_field | Static evaluation shared with host integrators | Keep tide nodes, wave sums and interpolation local. Their inputs come from Elixir tide tables and solid tides. Sharing the derivative code would change rounding. Revisit with a host time-variable field consumer, caller-supplied tables and tide baselines. |
| attitude / dynamics | BEAM boundary and pointing operations | Keep the binding. Revisit pointing when a standalone guidance caller needs it. |
| sgp4 / sgp4 | Shared host propagation with ground catalog batching | Retain the binding and mixed OEM interpolation. Revisit interpolation for an independent OEM consumer with split-time coverage tests. |
| astro / msis | Drag model reusing density profiles | Defer until the [coefficient table](../packages/orbital_astro/priv/nrlmsise00/README.md) generated into Rust at build time has a reviewed, build-script-free representation. |
| astro / ocean_loading | Site displacement solver reusing epoch sums | Defer until a caller supplies validated constituent tables and site results. |
| conjunction / pc3d | Risk evaluator sharing probability integration | Defer pending review of nalgebra and libm and independent tail cases. |
| maneuver_design / maneuver_design | Host correction for propagated goals and ordered budget replay | Keep request encoding, dense identity mapping and resource lifetime at the boundary. |
| contacts / network | Terminal assignment and directed service | Keep resolver callbacks in Elixir and column packing and resource lifetimes in the adapter. |
| resources / resources | Energy traces and ordered projections | Keep packing and scheduling local. |
| data_storage / recorder | Ordered resource histories | Keep packing and scheduler selection local. The portable library owns flow calculations and the host library owns FIFO attribution. |
| events / crosslink | Pair search reusing sign changes | Retain until a caller verifies boundary attribution and event counts. |
| coverage / coverage | Survey planner reusing dense access scans | Retain until a second caller validates gap statistics and memory costs. |
| reflector / illumination | [Reflector search and sizing](#reflector-and-stationary-holds) | Keep indexed table decoding, framing and evidence encoding local. |
| mission_analysis / resource | Battery, held heat and thermostat batches | Keep term decoding and dirty scheduling local. |
| mission_analysis / platform | [Mesh and stationary holds](#reflector-and-stationary-holds) | See [orbit generation](#orbit-generation). See [screened replay](#screened-replay). See [direct bus replay](#direct-bus-replay). See [articulated replay](#articulated-replay). |
| link / optical | Link planner sharing channel scans | Defer pending libm review and independent channel cases. |
| radiation / radiation | Exposure study reusing weighted integration | Retain until a caller validates endpoint weights and packed-array costs. |
| bench / observation and variational_rhs, link / wave_optics, attitude / control_target | Research replay, derivatives, FFT trials and target links | Keep private. Preserve rustfft, experiment optimization and linker constraints separately. Revisit only a demonstrated reusable subroutine. |

## Migration evidence and rollback

### Adaptive Cartesian arcs

The [numerical consumer](../examples/numerical_consumer/README.md) uses
`orbital_astro_numerical` with `orbital_trajectory`. Both are host libraries
owned by Astro. The solver also uses the checked central and degree-two
gravity expressions from `orbital_j2`. All edges stay inside Astro.

Create a [Cursor](../crates/orbital_astro_numerical/src/solver.rs) with
a Cartesian state in km and km/s, projected model epoch, elapsed horizon,
settings and ordered interior hard stops. Sample nondecreasing elapsed
seconds. A partial grid still permits a trial up to the horizon. Reuse the
cursor for subsequent samples so an interpolated output never restarts the
controller. Discard the cursor on integration failure. A hard stop lands
an accepted step without resetting the derivative. Discontinuities need
separate handling by the ground propagator.

Implement [Dynamics](../crates/orbital_astro_numerical/src/lib.rs) on the
prepared force or composite model. Stage time is the projected origin
plus the accepted node, then the stage increment. Stages may revisit a
time or run out of order. Keep one force's acceleration unchanged. For
multiple forces use `ordered` over the declared sequence. Without shared
data it starts with the first term. With shared data, prepare the stage
once before the first force, then sum from positive zero. Stop at the first
error. An environmental composite can supply one shared Sun evaluation
and its own typed provider errors. No provider selection, time conversion
or interpolation across a gap is implicit.

With retention enabled, `History::at` accepts elapsed seconds through the
last emitted sample. `EarthView::eme2000` declares Earth-centred J2000
inputs and binds the split reference label and scale to a relative clock.
Only use this view for Earth. Other centres can use elapsed queries.
The [packed rows](../crates/orbital_astro_numerical/src/dense.rs) are
runtime data. Each contains 50 little-endian doubles, the elapsed start
and stop followed by eight position triples and eight velocity triples.
The reader checks the size, visited search keys and selected row in
logarithmic time. Only use rows from the producer. The caller owns the
coverage limit and exact final state. Internal knots use the preceding
polynomial. The [ground guide](../packages/orbital_astro/docs/numerical_propagation.md#adaptive-integration-and-dense-output)
describes dispatch and the independent scalar implementation.

### Dated propagation replay

The [external application](../examples/propagation_replay_consumer/README.md)
feeds two integrated Earth arcs to the terrestrial transform, Greenwich
access, fixed-panel generation, regulated storage and recorder accounting.
The [study test](../packages/orbital_studies/test/propagation_replay_test.exs)
checks sampled and dense event products, serialized recovery and failure
ordering. The [resource test](../packages/orbital_mission_analysis/test/propagation_replay_test.exs)
maps elapsed TAI to physical TDB epochs and checks every interval. The
application owns service assignment. Solver breakpoints remain separate
from published eclipse events.

### Prepared environmental arcs

The [host composition](../crates/orbital_astro_forces/src/lib.rs) runs ordered
point or zonal gravity, fixed-mass exponential drag, differential third bodies
and one Earth-only finite-disk pressure model. See the
[standalone example](../examples/body_gravity_consumer/src/environment.rs).
Pass a nonempty vector of models to `Plan::new`, call `bind(true)` to
enable pressure contacts and move the result into a DOP853 cursor.
Use the same origin for both. Timed models require Earth-centred EME2000
and J2000 TDB. The origin must fit a split instant. Individual stage
queries use the original absolute binary64 seconds so a femtosecond
round trip cannot move a query across a boundary.

The plan binds at most 16 unique sources. Repeated requests share one
evaluation per derivative. Position errors then precede any force error.
With unique requests, each force queries its own inputs in declaration
order. The separate pressure margin evaluation queries its own Sun.
The [solver](../crates/orbital_astro_numerical/src/contact.rs) tests the outer
and two nested margins after the endpoint derivative. It probes possible
interior crossings by golden-section search and refines brackets with
[Chandrupatla's method](https://www.sciencedirect.com/science/article/pii/S0965997896000518)
to 1 µs in at most 64 iterations. It repeats the trial to the earliest
root more than 10 µs from either endpoint, preserving the initial derivative.
Probe evaluations count even if no root survives. A probe is separate from
the retained polynomial. The continuous switch does not count as a rejected
step. Use the ground path for impulses and discontinuous force changes.

`Numerical.propagate` and `propagate_at` retain preparation, validation and
evidence in OTP. Eligible arcs transfer immutable records once through the
numerical adapter. The [shared decoder](../packages/orbital_astro/native/ephemeris_wire/src/lib.rs)
also serves ephemeris batches. Unsupported variants and inconsistent
prepared identities select scalar execution before integration. A force,
coverage or solver error during integration ends the arc. To roll back,
select the scalar collector for environmental arcs, rebuild workers together
and retain the packed history reader. The independent Elixir collector,
Nx backends, fleet checkpoints and retry policy remain available.

### Gravity coast measurements

On an Apple M1 Pro with Rust 1.100, OTP 29 and Elixir 1.20, ten alternating
fresh-process pairs compared the public call and the scalar collector.
Each process warmed the case first. The orbit started at [7000, 0, 0] km
and [0, 4.7, 5.9] km/s at TDB 850000000.123456789123456. The regular grid
used 60 s spacing and default tolerances. Times are medians in ms.

| Work | Scalar | Native |
| --- | ---: | ---: |
| Point mass, one hour | 0.253 | 0.051 |
| Point mass, one day | 4.668 | 0.793 |
| Zonal gravity, one hour | 0.282 | 0.053 |
| Zonal gravity, one day | 5.207 | 0.780 |
| Point mass, one day, final sample only | 1.820 | 0.303 |
| Point mass, one day, 10,000 epochs | 13.511 | 3.455 |
| Zonal gravity, one day, retain all 375 steps | 5.452 | 0.846 |
| Retained propagation and station access | 11.172 | 5.370 |

A single interior query took 0.773 vs 0.336 µs. Access alone took
5.604 vs 4.194 ms with synthetic orientation and an equatorial site
at longitude −60° and 5° minimum elevation. Peak process RSS across
the mixed workload was 142 vs 123 MiB. The retained scalar term occupied
564,800 heap bytes. Native storage used 856 heap bytes plus 150,000
binary bytes. External term sizes were 184,466 and 150,720 bytes.
These are local measurements. Worker placement and network costs vary.

## Orbit queries

The host [ephemeris interface](../crates/orbital_trajectory/src/ephemeris.rs)
reports geocentric km and km/s. The [external example](../examples/ephemeris_consumer/README.md)
implements both a replacement model and a position-only provider.
Use `Ephemeris` for positions. Require `StateEphemeris` for velocity.
Bind the frame and clock with `domain().bind(frame, clock)` before a batch.
No conversion between EME2000, GCRF or TEME or between scales is implicit.

Use `Epoch::native` for the provider's binary64 coordinate or
`clock.split(label)` for floor seconds and a nonnegative femtosecond
fraction. J2000 zero is noon 2000-01-01 in the named scale. Relative
clocks subtract a dated zero before projection. A local split is an
undated label. `epoch.dated(clock)` requires a physical clock.
Projected providers reject unrecoverable split requests with `Resolution`,
except that exact original access knots retain their labels. A projected
collision with a different knot label is an error. Keep the returned
epoch for orientation. UTC uses 86400 labels per day. The caller owns
leap publication and scale conversion.

| Provider | Bounds and reconstruction |
| --- | --- |
| `Source` | Closed EME2000 calendar UTC anchors. Check the outgoing gap even on a knot, except at the last knot. Differentiate the cubic analytically or take one full J2 RK4 step above 10⁻¹² s. Position skips the final acceleration. |
| `ReferenceArc` | Local or dated relative seconds. The exact test is 0 ≤ (t + delay)/spacing_s < n−1, including when the rounded stop disagrees. Rotate both cubic position and derivative about Z. |
| SGP4 `Sgp4` and `Gcrf` | Closed split UTC bounds within ±2,000,000 calendar minutes of epoch. Queries subtract the original split label before conversion to minutes. Propagation can fail inside the span. The GCRF view also requires dated orientation at every trial. |
| Events `Anchors` | Closed EME2000 or GCRF knots. Hits use stored position and velocity. Direct interpolation uses a split duration, projected offset and four Hermite weights. Sampled refinement retains its projected width. |

A span permits holes. Propagate errors from every query. The orbit
alone needs no Sun or orientation coverage. Build `Source` from a daily
`Table`, two checked `Samples` slices (Sun and Cartesian anchors), a maximum
gap in seconds and `Reconstruction::cubic()` or `Reconstruction::zonal`.
Pass a validated `Coast` for zonal reconstruction. Direct reconstruction
takes an `OrbitSample` and reads the following sample only for cubic
interiors. The caller checks the output range. `Source` performs this
check for orbit queries.

Use `contacts::search` with UTC seconds on a continuous single-offset
span, `DiskRadii` and `ContactControls`. The grid reserves one source
query and three margin evaluations per time. Bisections charge each
evaluation and share queries at identical midpoint bits. Limit errors
include the failing bracket, attempted charges and counts of complete
roots. The platform adapter requests scalar search on any failure. The caller must establish continuous orientation support between
the endpoint probes. `Source::ground_report` returns the inertial position,
terrestrial position, terrestrial Sun unit direction, UTC seconds and
rotation. [The trajectory adapter](../packages/orbital_astro/native/trajectory_nif/src/lib.rs)
writes the last four fields as 16 big-endian doubles. Platform prepends
the three inertial components. Indexed illumination accepts that suffix. Search caches typed fixed observations and evaluations keyed by the exact UTC seconds bits.

`Table::resolve` returns TT seconds, ERA radians and `Eop` with UT1−UTC
in seconds and polar motion and celestial offsets in radians. Specify
`Predicted` policy, then select `Axes` and `Direction` for the matrix.
`OrientationError` distinguishes unavailable days, civil discontinuities,
rejected predictions and missing interpolation support. The ground
resolver retains its scalar fallback and first failing sample.

Use `Records::new` to borrow ordinary typed slices. `Days::new` checks
both UTC and UTC plus offset. Pole and correction grids need six samples
per stencil, including two leading neighbours. `Leaps::new` checks reverse
UTC and TAI starts, their offset relationship and the one-day offset bound.
A deleted UTC label or an inserted second without a civil label requires
scalar resolution. A non-UTC daily query can use TAI directly.
[The orientation adapter](../packages/orbital_astro/native/orientation_wire/src/lib.rs)
owns the header, fixed parameters and leap layout. Its native views allow
unaligned records without copying. Only the immutable producer-checked
inputs qualify for skipping the key scans.

`ReferenceArc::new` accepts uniform spacing in seconds, with finite
positive spacing, representable 6/spacing and distinct finite bounds.
Pass `Member { delay_s, cos, sin }` with the direction cosines of the Z turn.
Use the phase quotient even near rounded endpoints. Negative zero passes
the lower bound. Coverage and sizing supply 10 seconds, independent of
coverage frame timing. Both tangent weights scale with spacing. The
velocity differentiates the same position polynomial in seconds.

The simulator retains its forcing tape. To roll back, restore the three
concrete providers with their adapters, examples, dependency audit and
locks, rebuild native libraries and replay on matched workers.

### Earth state preparation

The [standalone replay](../examples/earth_frame_consumer/README.md) binds
absolute J2000 TDB seconds to the trajectory clock and evaluates a prepared
Earth-centred EME2000 ↔ ITRF transform. For a numerical stage pass
`Stage.model_seconds` directly to `orbital_trajectory::ephemeris::instant`.
Stages can repeat or go backwards. Bind the scale and origin once. Keep
the original split label when available and use `Epoch::projected` before
giving it to a binary64 trajectory interpolator.

[Orientation time](../crates/orbital_orientation/src/time.rs) converts
modern UTC with an explicit leap publication, TAI, TT and geocentric
Circular 179 TDB. `elapsed_fs` subtracts TAI coordinates before projection.
A deleted UTC label or an inserted second without a civil label returns
`CivilDiscontinuity`. A daily TAI query can still resolve UT1 during the
insertion. The continuous offset comes from the selected midnight.

Call `Table::resolve_state` with a dated epoch and daily data or fixed
EOP plus explicit rates. Then call `Table::kinematic` with GCRF or EME2000,
direction and composition order. The prepared forward path multiplies
the bias into the celestial factor before polar motion. Tree traversal
composes the completed terrestrial edge with the bias. Both invert the
complete GCRF edge before applying inverse bias. Access still rotates
vectors successively. These orders can differ in the final bits.

The [ground API](../packages/orbital_astro/README.md#earth-orientation)
retains provider selection, scalar diagnostics, evidence and independent
round-trip validation. Studies passes scenario endpoints to
`Timeline.prepare_epochs/3`. Supported batches share the Rust TT conversion.
Exact CIP, historical civil times, UT1 inversion, alternative scales,
translated origins, legacy equinox frames and TEME retain scalar handling.
This path makes no force calls. A shared environmental stage must still
prepare positions before orientations, even when only orientations repeat.
Keep custom UTC leap selections on their original force paths.

### Fixed-site access

Bind `Access::new(&orbit, orientation)` to an EME2000 or GCRF ephemeris.
Use a matching scale with J2000 or dated relative seconds. Local seconds
require constant rotation. `grid([start, stop], controls)` takes a closed
interval and retains split endpoints. It rejects excluded stops and
unresolved grid spacing. Search brackets refer only to the queried model.
Check `GridReport.issues` before accepting windows. Short passes can escape
the grid. The anchor-only `ground_grid` retains the ground conversion near
zero and `sample_windows` preserves the original segment refinement.

The [SGP4 view](../crates/orbital_sgp4_ephemeris/src/lib.rs) and station
rotation borrow the same `Earth` in the [example](../examples/access_windows_consumer/src/station.rs).
Use `Sgp4::gcrf` before station lookup. For a state, apply
`itrf_to_gcrf.compose(teme_to_itrf)` once. The first leg uses UT1 GMST82,
frozen poles, zero s′ and LOD-corrected spin in terrestrial axes. The
inverse CIO edge includes pole and celestial rates. Velocity in km/s is
Mv − ω × Mr with ω in target axes. Position uses the identical matrix
without requesting rates. Missing derivatives can therefore refuse a
state at a valid position. Scalar queries check span, propagation and
frame in that order. Propagation codes follow the catalog adapter.
Rollback restores the previous sampled library, adapter and examples
together and removes the wrapper and its registrations. No wire change.

[Products](../packages/orbital_events/lib/orbital/events/events/products.ex)
and both sampled detectors use
[orbital_events_access](../crates/orbital_events_access/src/lib.rs) for
continuous Hermite states. This ports two Elixir calculations. Separately,
the Earth orientation adapter now shares its typed time resolution through
[orbital_orientation](../crates/orbital_orientation/src/time.rs).
The position path applies celestial and polar rotations successively.
Multiplying the two matrices first changes rounding. The frame batch
adapter retains its existing combined matrix. The coverage adapter retains
its different spin, sensor constraints and distance-based margin.

The [frozen pass](../packages/orbital_events/test/access_reference_test.exs)
distinguishes grid bisection, Chandrupatla, fraction bisection and linear
crossing. The [differential cases](../packages/orbital_events/test/access_parity_test.exs)
compare complete terms and binary64 anchor elevations with the scalar
evaluators for equatorial and 51.6° inclined arcs. Call counts distinguish
native batches from scalar retries. Fixed parameters carrying a continuous
UT1−TAI offset use the scalar evaluator because the packed fixed record
only stores UT1−UTC. The [worker test](../packages/orbital_events/test/access_workers_test.exs)
checks ordered completion, deterministic result and module digests, boundary
failure and lost-result replay on two local peers. The independent ground
RK4 replay and [Cargo example](../examples/access_windows_consumer/README.md)
each find 14 target and 14 station windows. These are loopback checks,
without cross-host transport or persistent recovery.

On arm64 Darwin with OTP 29 and Elixir 1.20, seven alternating warm pairs
used the previous Elixir modules and current public calls in fresh tasks.
A day of 1,441 equatorial states at 60 s spacing used a 7000 km radius,
0.0011 rad/s and 5° mask. Spin and nominal used TDB, supplied daily EOP
used UTC. All paired results matched exactly. Median elapsed milliseconds
include conversion, validation and event assembly. The columns give old / new.

| Model | Single product | Ten stations | Station detector |
| --- | ---: | ---: | ---: |
| Constant spin | 6.069 / 1.823 | 46.385 / 7.212 | 1.552 / 1.383 |
| Nominal | 12.302 / 2.387 | 112.146 / 8.766 | 4.392 / 1.545 |
| Supplied EOP | 15.190 / 2.396 | 137.075 / 8.538 | 5.725 / 1.616 |

Packing took 150–160 µs. The single-site dirty call including Rustler
conversion took 659, 1269 and 1223 µs respectively. The remaining single
product cost includes source creation, report decoding and metadata.
Standalone release Rust took 437 ns per grid anchor including midpoint
and root work (median of eleven sets of 100 one-day searches).
A two-anchor empty synthetic product regressed from 15 to 19 µs and its
detector from 6 to 23 µs. The fixed call cost matters on small inputs.

At return, nominal ten-station caller memory growth fell from 8,703,112 to
1,238,456 bytes. Referenced binary bytes rose from 1,056 to 208,560.
The external term stayed 499,518 bytes. These are process snapshots, not
peak RSS or a native allocator measurement. Site chunks hold at most
sixteen reports. For three nominal stations, preparing a full position
cache and then calling individually took 30.799 / 17.061 ms and increased
caller growth from 3.75 to 6.71 MB. Studies now passes its prepared timeline
directly for Hermite arcs and batches stations, preserving catalog order.
Dense sources still share the original position cache. A second seven-pair
trial compared that original three-station preparation and dispatch with
the new batch, excluding propagation and publication. Median time fell from
22.419 to 3.130 ms for spin, 31.148 to 3.987 ms for nominal and 35.061 to
3.923 ms for supplied EOP. For nominal, caller growth fell from 3,747,336
to 995,440 bytes and referenced binaries rose from 1,056 to 127,864 bytes.
The ordered terms matched exactly and occupied 150,180 external bytes.

To roll back the ground switch, route `Access.prepare/2` to its unsupported
result (`nil`) and restore the prior Studies dispatch for the original cache
cost. This uses the preserved scalar algorithms. To remove the build
dependency too, revert the adapter, member and registration changes together.
Keep the typed time resolution paired with its Earth orientation caller.

### Contact network

The [host crate](../crates/orbital_contacts_network/src/lib.rs) extracts existing
native calculations from the [Contacts adapter](../packages/orbital_contacts/native/network/src/).
Assignment, routing and delivery share one immutable plan. A declared chain
needs both available and assigned service and may need skipped support windows.
Keeping those views together avoids exporting a second plan construction
protocol. Station packing, whole-window contention and recorder FIFO debits
have different capacity rules.

The [standalone application](../examples/contact_network_consumer/README.md)
and [ground API](../packages/orbital_contacts/README.md#network) use seconds
on one axis, half-open service and ascending identifier indices. The checked
light merge includes interpolation brackets. The adapter streams prepared
geometry directly from native-endian columns. Supply ordered exact service
for each requested connected component and bound both directions honestly.
A failed advance consumes the session. On the ground, zero batch size and
argument decoding errors precede the take. Resolver tasks and locks stay
outside the library.

The assignment heuristic applies simultaneous changes before competing for
terminals. It does not optimize the entire horizon. Snapshot queries emit
indexed rows directly into the caller's storage. Widest paths minimize
latency at the source's bottleneck. A rate floor can survive overflow of
the latency sum, in which case there is no representable path. Scheduled
delivery permits waiting, so later readiness cannot improve earliest arrival
in exact arithmetic. Use an epoch and units that resolve each transmission
in binary64. A finish indistinguishable from its start is unusable.

Bookings belong to one plan and validate a full batch before mutation.
Ground delivery starts empty on each call. Elixir orders flows, computes
totals, upgrades missing service from deferred evidence and publishes relay
reports. A chain never books service. The policy does not implement custody
or globally optimal flow scheduling.

[Host references](../crates/orbital_contacts_network/tests/) recompute terminal
competition, enumerate simple paths and try every eighth-second departure on
the bounded graph. Dyadic expectations and baseline digests are exact. The
[existing randomized comparison](../packages/orbital_contacts/test/network_test.exs)
allows 1e-10 seconds for independent non-dyadic arrival calculations.
[Two loopback workers](../packages/orbital_contacts/test/network_workers_test.exs)
rebuild their own plans, exchange plain evidence, swap placement and retry
lost work explicitly. There is no persistent session or plan checkpoint.

```sh
tools/test --jobs 1 --only-changed orbital_contacts -- --include integration test/network_workers_test.exs
tools/test --jobs 1 --only-changed orbital_dynamics -- test/optical_crosslink_test.exs
```

Five alternating pairs of the [100-spacecraft day](../packages/orbital_dynamics/dev/network_bench.exs)
with concurrency eight on an eight-core arm64 host (OTP 29, Elixir 1.20)
used fresh VMs and prebuilt modules. The median wall time including input
preparation, conversion and hashing was 2.22 s before and after extraction.
Median peak RSS was 239.5 and 243.1 MB respectively. Assignment took 382 and
381 ms. After subtracting the benchmark's digest time, latency queries took
20.2 and 20.5 ms and widest queries took 32.2 and 32.0 ms. Delivery took 6.86
and 6.44 ms. All ten digests matched, including both 27,648,000-byte tables,
2,894 assigned segments and 100 flows. These are bounded local measurements.

Revert delivery, routing and assignment together with the consumer and
registration changes to restore the package-local kernels. Keep the frozen
ground tests for comparison.

### Contact contention

[Contact planning](../packages/orbital_contacts/README.md#contact-contention)
and campaign planning share the same host sweep and advisory ranking.
Rust returns positions and per-resource ordinals after filtering. Elixir
supplies the canonical key, resolves policy values, preserves raw start
ordering on external reports and publishes original rows. Station packing
continues to receive the chosen and deferred IDs through allocation.

The [frozen sweep and pair enumeration](../packages/orbital_contacts/test/support/frozen_contention.ex)
check [generated groups and report digests](../packages/orbital_contacts/test/contention_test.exs).
A sorted event sweep counts intersecting pairs in O(n log n) time, removing
ends before counting starts. Duration sums retain left-to-right binary64
operations. Events at −0.0 and +0.0 now share one instant. Previously map
iteration could create a false peak when one window ended and another
started across zero within a longer window. This can change the reported
peak, operator display and digest for such inputs. The selected IDs,
pair count and durations are unchanged. If finite inputs overflow a duration
sum, the batch now raises `ArgumentError` at the native boundary. The former
Elixir arithmetic raised `ArithmeticError`.

Use unique string IDs. Integer `1` and string `"1"` remain separate station
keys but can produce identical group IDs, which packing would combine.
Override keys that normalize to the same text still compete in map order.
Packing retains its existing map-order limitation. The [worker replay](../packages/orbital_contacts/test/capacity_workers_test.exs)
checks module and adapter identity, boundary errors, reversed completion
and retry after loss on two local peers. Cross-host transport and persistent
recovery remain untested.

On arm64 with OTP 29 and two schedulers, 11 alternating warm pairs
compared original and native paths. Times are median microseconds with
approximate 10th–90th percentiles. Ratios are paired native / original
medians. Each station had three overlapping contacts with one spacecraft.
Grouping used the frozen sweep, ranking used the original default sort and
duplicate check. Both include preparation, conversion and reconstruction
of comparable results. Whole callers used the original modules and checked
exact deterministic term bytes. Allocation included calendar overlay and
half-capacity packing. Dense annotation used one station and 900 concurrent
windows. These timings describe the tested inputs only.

| Work | Rows | Elixir | Native path | Ratio |
| --- | ---: | ---: | ---: | ---: |
| Group | 3 | 10.9 (10.7–11.0) | 5.19 (4.62–7.75) | 0.476 |
| Group | 900 | 3593 (3546–3652) | 1181 (1102–1212) | 0.329 |
| Group | 18000 | 202171 (89576–203720) | 31460 (30067–32753) | 0.156 |
| Rank | 3 | 3.43 (3.39–3.52) | 4.85 (4.80–6.36) | 1.416 |
| Rank | 900 | 1115 (1105–1125) | 1101 (1092–1118) | 0.986 |
| Rank | 18000 | 27951 (25865–33431) | 26829 (21419–33100) | 0.980 |
| Annotate | 3 | 104 (102–106) | 83.6 (79.7–90.8) | 0.797 |
| Annotate | 36 | 946 (908–968) | 820 (810–858) | 0.878 |
| Annotate | 300 | 7940 (7615–7999) | 6648 (6533–6707) | 0.842 |
| Resolution report | 3 | 106 (103–109) | 103 (102–107) | 0.987 |
| Resolution report | 36 | 1070 (1058–1093) | 973 (962–1010) | 0.908 |
| Resolution report | 300 | 8491 (8399–8536) | 7732 (7691–7832) | 0.916 |
| Allocation report | 3 | 1380 (1355–1660) | 1353 (1340–1523) | 0.979 |
| Allocation report | 36 | 14909 (14651–15037) | 14420 (14324–14534) | 0.965 |
| Allocation report | 300 | 123179 (122406–123647) | 119295 (118815–120856) | 0.967 |
| Dense annotation | 900 | 77897 (76868–79739) | 17281 (16927–17398) | 0.220 |

For 3, 900 and 18,000 rows, prepared grouping calls took 2.50, 361 and
9157 µs versus 0.80, 242 and 5047 in optimized standalone Rust. Prepared
ranking took 2.45, 242 and 5122 versus 0.17, 35 and 702. The differences
include decoding, scheduling, encoding and harness variation. Dispatch
made the smallest ranking slower and scaled ranking differences were
within variation. Keeping one dirty CPU path bounds scheduler exposure.
At 300 rows, re-stringifying the already converted candidate maps alone
cost 150 µs. The ground caller now skips that pass and derives each
reported priority and its source together. Full allocation saw modest
gains. At 300 rows reductions fell from 13.86 to 12.80 million, with
7.64 MB process snapshots on both paths. Peak RSS was 319 MB for the
combined trial. These snapshots do not measure total allocations.

To roll back, revert the ground switch and restore the old metrics, then
remove the adapter and library registration together. Rebuild Contacts,
restart matching workers and replay the fixtures. Recheck any reports
with both signs of zero.

### Repair objectives

[Replanning](../packages/orbital_replanning/lib/orbital/replanning/repair_orchestration.ex)
scores a completed repair before constructing the score timeline, objective
tradeoff, review and handoff. Each strategy branch needs that complete
artifact before preparing the next branch. The [adapter](../packages/orbital_replanning/native/repair/src/lib.rs)
therefore sends one repair at a time, including all surviving activities
and ordered deltas. At most 256 activities and deltas combined run on a
normal scheduler. Larger inputs use a dirty CPU scheduler.

The [host library](../crates/orbital_replanning_repair/src/lib.rs) reuses
Campaign's checked integer and binary64 operations. Replacement eligibility,
protected work, policy defaults, report interpretation and the independent
[contract checks](../packages/orbital_replanning/lib/orbital/replanning/contracts/campaign_repair_score_contracts.ex)
stay in Elixir. The [standalone example](../examples/replanning_repair_consumer/README.md)
compares two equal moves with a canceled contact.

- Sum scores and movement seconds separately in activity order from
  integer zero. Missing values contribute floating zero. Preserved work
  can carry earlier movement metadata. Only moved, replaced, canceled
  and suppressed deltas count as changes. Negate each weighted schedule
  product, retaining signed zero. Strategy multiplies the sum of these
  two penalties by its stability weight.
- Multiply each negated pressure count by the risk weight. Include only
  positive counts even when the weight is zero. Calendar pressure counts
  matching rows plus distinct selected allocation IDs absent from those
  rows. Sum present terms in binary key order, as in the ground map of
  at most 17 entries. Require exact kinds, signs and values on matching
  builds. Use separate binary64 operations with ties to even.
- Ground values outside signed 64-bit integers or finite floats of
  magnitude at most 1e50 use VM arithmetic. Evaluate potentially failing
  sums and products before later evidence. Checked integer overflow
  replays the prepared repair on the VM. Standalone Rust reports overflow
  or non-finite arithmetic to its caller.

Run `tools/test --jobs 1 --only-changed orbital_replanning -- test/repair_scores_test.exs test/repair_workers_test.exs --include integration`.
Two local peers exchange placement and retry a lost unpublished request
on the survivor. There is no partial recovery or persistent scoring state.
To roll back, revert the switch, restore the original Elixir preparation
and retain the shared member and adapter while replacement ranking uses them. Rebuild on
matching workers and replay the repair and strategy fixtures.

### Contested calendar replay

The [independent Cargo application](../examples/contested_schedule_consumer/README.md)
and [Dynamics replay](../packages/orbital_dynamics/test/contested_test.exs)
share a dated pass, a pre-service charge snapshot and a provider calendar.
The earlier five planning cases, coupled resource simulation and both
dated arcs keep their own clocks and numerical references. The new case
composes existing callers without adding a production workflow.

| Production boundary | Rust computation | Ground work and independent checks |
| --- | --- | --- |
| Optimization LocalSearch, certificates, Campaign policy search and Studies grids | Ported axis moves and grid ordinals, then ordinary score reduction and ranking | OTP binds axes, calls scoring and feasibility functions and publishes certificates. Scalar generators also serve exceptional inputs. The calendar checks generation gaps and excluded scores independently. |
| Mission Analysis shared demand and capture routes | Ported joint and bounded selection, cost reservation and capped debits | OTP admits work, orders waves, checks actual visits and computes interval summaries. Exhaustive subsets check joint quality. Larger asset-ordered routes have no fleet optimum guarantee. |
| Contacts Network and RelayDataPath | Extracted existing native assignment, snapshots, delivery and chain evaluation | The binding owns packed buffers, locks and handles. OTP resolves optical windows and ceilings, RF light time, flow order, statistics and chain checks. Direct callers use assign and deliver. RelayDataPath calls chain. The calendar replays each booked interval. |
| Replanning StrategyBranchEvaluation | Ported Campaign activity, completion and objective arithmetic | OTP classifies risks, prepares resource margins, checks approvals and publishes branches. Check raw terms separately from hard volume eligibility. |
| RepairOrchestration | Ported completed repair objectives | OTP derives pressure counts and timeline decisions after projection. Check score components against accepted work only. |
| RepairReplacementTransitions | Ported observation and downlink offer scores and ordering | OTP filters in raw term order, removes duplicates, builds reports and accepts changes chronologically. Pairwise comparisons check semantic precedence and ID ties. |

Scheduling uses checked i128 with the selected VM conversion profile.
Search widens integral moves from i64 to i128. Ranking can accumulate
i128 totals. Strategy and repair retain checked i64 and their respective
exceptional ground paths. The adapters decode numbers, choose bounded
calls and encode results. Equal comparisons on this small calendar do
not make the integer conversion profiles interchangeable.

Keep verified route and fleet search, relay selection, interval and site
sets, mission inventory and contact ledgers with Mission Analysis. They
have separate admission, replay and resource contracts. Contacts owns
mixed identifier handling and repeated link reports. Resources owns
repeated projection reports. Replanning owns raw overlap, candidate
eligibility and feedback policy. Campaign and Campaign Evidence retain
wider refresh, latency and evidence work. Optimization retains stochastic
generation, Pareto and exceptional inputs. None of these paths acquires
a fleet optimality or durable commitment guarantee from this replay.

Replanning tests overlap against every accepted activity. In this replay
the locked observation on leo_2 at [10, 75) excludes the proposed leo_1
observation at [70, 80). This conservative policy goes beyond physical
conflicts between observations on different spacecraft. The repair
artifact ranks survivors and gives no explanation for filtered offers.

Run `tools/test --jobs 1 --only-changed orbital_dynamics -- test/contested_test.exs --include integration`.
The coordinator checks builds, reorders results and explicitly retries
one lost input. Callbacks can repeat. Only plain evidence crosses the
boundary. Loopback timings include conversion and exclude peer startup.
The supported calls do not expose Rustler encode and decode separately.
Removing the application, registrations and tests requires no data
migration or worker change.

On an M1 Pro, eleven warm shortened ground calls with collection before
each trial gave these elapsed times. An external timing copy split the
stages and matched the complete production-caller result exactly.
Percentages divide each median by the median total.

| Stage | Min / median / max ms | Share |
| --- | ---: | ---: |
| Search | 0.076 / 0.082 / 0.094 | 0.04% |
| Plan and summary | 0.062 / 0.070 / 0.115 | 0.03% |
| Allocation | 1.508 / 1.533 / 1.604 | 0.74% |
| Repair | 21.82 / 22.23 / 22.62 | 10.80% |
| Strategy | 60.36 / 61.00 / 64.12 | 29.62% |
| Network | 0.065 / 0.073 / 0.141 | 0.04% |
| Ledger | 0.068 / 0.084 / 0.148 | 0.04% |
| Evidence and two threshold strategies | 117.94 / 119.70 / 130.27 | 58.13% |
| Complete | 203.98 / 205.91 / 215.48 | 100% |

Replanning strategy workflows dominate this case. For scale, a separate
three-offer selection took 506 µs, including 488 µs of link and resource
reports, about 0.24% of the complete call. Overlap was below timer
resolution. In synthetic stress with 1000 offers against 1000 held rows
and only two survivors, Replanning overlap took 108.45 ms of 175.81 ms
selection (62%) and Resources reports 56.93 ms (32%). These isolated
medians measure a different workload and do not predict fleet cost.

### Replacement ranking

[Selection](../packages/orbital_replanning/lib/orbital/replanning/repair_replacement_selection.ex)
runs once for each missed downlink or failed observation that reaches
the replacement transition. OTP checks intent, protection, horizon,
degradation, rejection and current occupancy before dropping duplicate
IDs among survivors. Raw overlap uses Erlang term ordering. Each projection
includes accepted work, the offer and later planned activities. Contacts
and Resources still build full reports for each survivor.

[Host Rust](../crates/orbital_replanning_repair/src/replacement.rs)
receives eligible offers with byte IDs, semantic matches, scores, times in
seconds, pressure flags, optional link volumes in MB and optional resource
risk counts. It subtracts churn cost, movement cost, station, intent,
contention, link and resource costs in that order. Only a positive excess
of required volume over selected capacity incurs link pressure. Each
resource indicator costs one risk weight. Missing summaries contribute
floating zero. The schedule penalties retain signed zero and the other
penalties export positive floating zero for zero cost.

A semantic match wins first, followed by higher score, less movement,
earlier start and smaller byte ID. The stable permutation indexes all
input rows. The [example](../examples/replanning_repair_consumer/README.md)
checks a shortened grant and a second failure with no free window.
Eligibility and acceptance belong to the caller. No speculative calculation
debits inventory. Each accepted choice changes the next eligible set.

The [binding](../packages/orbital_replanning/native/repair/src/replacement.rs)
runs up to 128 offers and 16 KiB of combined IDs on a normal scheduler.
Larger batches use dirty CPU. Empty sets skip dispatch. Nonbinary IDs and
values outside the repair arithmetic bounds above use the VM. Preserve
the order of potentially failing arithmetic and report reads. Checked
integer overflow reuses prepared evidence on the VM. Require exact
numeric kinds, signs, ranks and artifacts on matching workers.

Run `tools/test --jobs 1 --only-changed orbital_replanning -- test/replacement_batch_test.exs test/replacement_replay_test.exs test/repair_workers_test.exs --include integration`.
Retry a lost unpublished request explicitly. Computation may repeat.
The peer test checks a single projected debit in the accepted result.
For rollback restore the VM ranking path and transition metadata together,
remove the ranking entry points, rebuild matching workers and replay the
fixtures. Keep the completed repair scorer and its binding.

### Strategic branch scoring

[Campaign strategy](../crates/orbital_campaign_strategy/src/lib.rs) scores
typed branch evidence. The [standalone example](../examples/campaign_strategy_consumer/README.md)
also applies hard constraints and ranks the survivors. Run
`tools/check_rust_consumers` for path dependencies and repeat with `--git`
for a pinned checkout. Both run offline after provisioning.

`Orbital.Replanning.strategy/1` prepares repairs, reports, risk labels and
policy decisions sequentially. It counts approvals **before** policy changes,
preserves the distinction between a missing target and an empty string,
and supplies the scoped priority ratio only when target IDs are required.
Campaign binds the risk predicates once per strategy. The mandatory
[adapter](../packages/orbital_campaign/native/strategy/src/lib.rs) scores
ordinary rows in one call. Up to eight branches, 128 total activities and
objectives and 16 KiB of IDs use a normal scheduler. Larger batches use a
dirty CPU scheduler. Results return in input order. OTP attaches objective
summaries, sorts by descending expected score then ascending ID, binds
hard evidence to the complete term map and publishes review and handoff
artifacts. Approval, authority, counterfactuals and rejection order remain
ground decisions.

- Activity scores sum from integer zero in plan order. Missing scores
  contribute floating zero. Coverage excludes nil targets. Revisit counts
  repeated observations even of nil targets. Balance uses all activities
  with a scenario and equals one over one plus the frequency spread,
  or zero for no scenarios.
- Latency sums the first minimum nonnegative difference in seconds per
  observation within a scenario, including nil scenarios. Missing matches
  contribute 0.0. This score does not establish delivery. The independent
  collection latency satisfaction report retains its own witnesses.
- OTP matches contacts and decimal MB to objectives. For each objective
  take the lower applicable completion ratio capped at one, then average
  in declaration order. Positive MB requirements suppress the contact
  ratio unless `required_contacts` is explicitly numeric. Without objectives
  use the prior-plan contact default. Resource impacts retain their own
  filtered pre-policy downlink evidence calculation in OTP.
- Fuel margin defaults to 1.0 and is quartered outside preservation mode.
  Add signed churn and move terms before weighting. Resource and feedback
  adjustments are already signed. Negate latency and counts before
  multiplying. All 46 specific pressures contribute, including zeroes.
  Subtract their counts from total risks with a floor of zero. Multiple
  matches can consume the entire generic residual.
- Fold the 59 contributions in `Term::ALL` order, starting with mission
  value. Multiply raw score by branch probability, then probability weight.
  Keep all 62 keys, signed zeroes and numeric types. Sorting by key would
  change cancellation and evidence identity.

Use checked signed 64-bit integers and finite binary64 with separate
operations. Require exact terms and decisions on matching builds. OTP
immediately evaluates rows with wider inputs, non-binary non-nil identities,
invalid arithmetic inputs, float magnitudes over 1e50 or positive required
MB below 1e-50. This preserves error order before the next repair.
These conservative bounds leave headroom for sums, ratios and products.
Checked integer overflow replays only the affected prepared row with VM
arithmetic, without repeating a repair. Malformed adapter tuples fail.

Run `tools/test --jobs 1 --only-changed orbital_replanning -- test/strategic_scores_test.exs test/strategy_workers_test.exs --include integration`.
Two loopback workers swap complete requests and retry an unpublished result
after loss. There is no partial branch resume. To roll back, revert both the
batch switch and preparation split, remove the adapter and its registrations,
rebuild Campaign and restart matching workers. Replay the strategy eligibility,
pressure and review fixtures before resuming publication.

### Campaign feasibility

The [host library](../crates/orbital_campaign_feasibility/src/lib.rs) takes
ordered `Candidate` values. Pass the iterator returned by `evaluate` to
your own selection code or use each `Outcome::eligible()` when building
ranking inputs. The [example](../examples/campaign_feasibility_consumer/README.md)
uses the energy library, both constraints and generation-order ties.
A missing check is `None`, invalid input is `Some(Err(...))` and a measured
failure is a successful check with `passed == false`. Both checks must pass.

`ChargeTrace` visits initial SOC, each before/after pair and final SOC.
Fractions and the floor lie in [0, 1]. The first minimum wins ties.
`Position` indexes activity pairs from zero so callers can recover the
limiting epoch. For `Downlink`, supply nonnegative potential capacity as
pass bits or budget MB (8,000,000 bits per decimal MB) and a positive
required volume in MB. Completion divides supported by required before
capping at one. Overflow invalidates the check before clipping. Shortfall
is required minus supported, floored at zero. Minimum SOC and completion
use inclusive lower bounds. Shortfall has a nonnegative inclusive upper
bound. Signed margins are positive on the satisfying side. Comparisons use
the measured binary64 value directly. All inputs must be finite.

Campaign validates the registry, parameters and source artifacts in
alternative order after scoring. Pass key presence takes precedence.
One batch evaluates the numerical inputs before ranking. Certificate
replay uses the same batch. Replanning evaluates one branch at a time
to keep policy and normalization errors in order. The adapter retains
original SOC terms, integer shortfalls and exact threshold terms. Downlink
rows with any integer outside ±2⁵³ retain VM arithmetic and comparisons.
The adapter retries on dirty CPU above 64 candidates or 512 activity pairs.
No numerical result authenticates an artifact or authorizes a recommendation.

Run `tools/test --jobs 1 --only-changed orbital_campaign -- test/feasibility_workers_test.exs --include integration`
for two loopback peers, reversed completion and retry after worker loss.
Use identical builds on all nodes. To roll back, revert the caller switch,
then remove the adapter and its workspace registration together, rebuild
Campaign and restart workers. Replay the frozen campaign and replanning tests.

On an eight-core arm64 host with OTP 29.0.5, Elixir 1.20.4 and release
Rust 1.100.0, 15 warm alternating pairs checked exact output equality.
The original feasibility, selection and replanning modules were loaded
under separate names alongside the new implementation. Both used the
same ranking and certificate machinery. Full evaluation starts with
prepared registry state and includes artifact validation and assembly.
The last two full cases reached this fixture's JSON limits for candidate
count and trace length. Times are median microseconds per call. Ratios
are paired medians with 10th and 90th percentiles. Process sizes are
post-loop task samples, sensitive to GC and excluding native allocations.

| Candidates × activity pairs | Original | New | New / original | Reductions | Process KiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 × 0 | 192 | 195 | 1.026 [0.988, 1.064] | 26334 → 26249 | 119 → 74 |
| 3 × 0 | 582 | 580 | 0.998 [0.966, 1.014] | 78564 → 78558 | 172 → 119 |
| 17 × 0 | 3091 | 3229 | 1.044 [1.016, 1.108] | 443429 → 444532 | 1089 → 417 |
| 38 × 0 | 7039 | 6966 | 0.995 [0.970, 1.032] | 989372 → 992741 | 674 → 673 |
| 1 × 169 | 15365 | 15344 | 0.997 [0.975, 1.028] | 2038516 → 2037961 | 1090 → 673 |
| Three replanning branches | 908 | 934 | 1.013 [0.997, 1.056] | 158105 → 158319 | 192 → 192 |
| Three-plan campaign selection | 25947 | 25941 | 0.997 [0.966, 1.071] | 3943469 → 3943464 | 2850 → 2850 |

The [numeric reference](../packages/orbital_campaign/test/support/feasibility_reference.ex)
and NIF both include the same tuple packing below. The binding column
uses already packed inputs. Standalone timings collect Rust outcomes from
borrowed slices. The final stress case bypasses JSON admission and runs on
dirty CPU. At the normal scheduler limit the packed call took 28.28 µs at
the 90th percentile of loop averages. Small batches pay conversion overhead.
There was no measurable end-to-end improvement.

| Candidates × pairs | Reference µs | Packed NIF µs | Paired ratio | Binding µs | Standalone µs | Process KiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 3 × 0 | 0.27 | 0.52 | 1.898 | 0.41 | 0.05 | 6 → 6 |
| 17 × 2 | 2.10 | 4.31 | 2.058 | 3.32 | 0.20 | 29 → 21 |
| 64 × 8 | 34.82 | 27.80 | 0.800 | 18.14 | 1.54 | 311 → 107 |
| 65 × 2048 | 13562 | 7328 | 0.547 | 3606 | 337 | 15982 → 10909 |

### Deterministic search generation

The [host library](../crates/orbital_optimization_search/src/lib.rs) has no
dependencies. The [external caller](../examples/search_generation_consumer/README.md)
combines it with ranking. Mix builds the [search binding](../packages/orbital_optimization/native/search)
separately from ranking. Both are required. No worker, callback or persisted
map crosses the Rust library boundary.

Local search and certificate construction request one poll of 1–32 stepped
axes. Rust sorts names by bytes, then attempts decrease and increase. The
seed occupies generation zero. Bounds reject before the offer limit of
1–65 including the seed (default 17). Every rejected attempt retains its
original index. Evaluation budgets apply separately. Ground code constructs
IDs, parameter maps and explanations. Campaign selection still builds plans
before scoring. Trace and certificate checks use the [scalar generator](../packages/orbital_optimization/lib/orbital/optimization/search/local/reference.ex)
after shared input validation.

Signed 64-bit integer moves widen to signed 128 bits. Mixed moves use
binary64 and compare against integer bounds without rounding those bounds.
Non-finite results raise the original arithmetic error. Any wider stepped
integer or more than 8192 bytes of stepped names selects scalar generation
for the whole request. Unstepped values stay on the ground. These exceptions
share the audit implementation. Test exact number kinds and same-build bits.

Studies expands a manifest before running the study. Rust checks the product
and returns up to 512 one-based epoch-major index triples per call. Duplicate
rows remain distinct. OTP binds epochs, frames and vectors and appends each
burn to the existing maneuvers. Axes beyond BEAM tuple arity use the original
list enumeration. Native pages bound temporary work. The complete scenario
list still needs ground memory.

Run `tools/test --jobs 1 --only-changed orbital_dynamics -- test/search_replay_test.exs --include integration`
for [local and loopback replay](../packages/orbital_dynamics/test/search_replay_test.exs).
Two supervisors exchange placements and explicitly retry a lost result.
Count each published certificate once. Retry and verification execute the
callbacks again, so callers must supply deterministic evaluators. Search
adds no persistent recovery mechanism. To roll back, restore the scalar
delegates in Local and Grid, rebuild and restart matching workers, then
replay the frozen cases. The standalone crate and audit paths can remain.

On an eight-core M1 Pro with OTP 29.0.5 and Rust 1.100, 15 warm pairs
compared the original ground functions with the new calls including
conversion and alternating call order. Median paired time ratios were
1.008 for three-plan campaign selection, 1.013 for building and verifying
a three-candidate certificate and 1.002 for loading and running the
four-scenario burn study. These
measurements show no material end-to-end improvement. One integer axis
with the default limit took 3.67 versus 3.64 µs, while 32 took 173 versus 138 µs.
A 512-cell page took 6.3 µs including encoding. The grid iterator allocates
nothing. Its binding holds one page of triples and a temporary list of
term handles. The poll allocates one vector of at most 64 attempts. The
binding also buffers axes, names, move tuples and their list handles.
The isolated 4160-cell grid increased from 2.37 to 3.07 ms and post-loop
process memory from 2.43 to 3.36 MiB. An earlier run with the default
toolchain took 2.99 versus 2.92 ms and 3.36 MiB each. Memory snapshots
exclude native allocations and depend on collection timing.

### Candidate ranking

[Campaign selection](../packages/orbital_campaign/lib/orbital/campaign/planner/local_search_selection.ex)
builds each alternative plan and supplies its first timeline score. Local search
normalizes each callback result immediately. One batch sums ordinary rows before
feasibility preparation. A second ranks after all evaluations. The adapter retries
on dirty CPU above 65 rows, 256 terms or 8192 total name or ID bytes per call.
Ranking also uses dirty CPU for integers outside i64. There is no native worker pool.

Standalone callers supply finite binary64 or i64 terms to `score` and use
`rank` with an input seed index. Integer partials use checked i128. The first
float converts the accumulated integer once. Comparisons remain exact across
types, so a winning integer can have a rounded improvement of zero. Equal
keys retain input order. IDs break generation ties and need not be unique.
The result gives ordered positions and relations, the eligible prefix length,
an optional winner, input-order deltas and optional directional improvement.

The standalone default rounds integers to nearest with ties to even.
`score_with` and `rank_with` also support `Conversion::Limbs64`. The
[64-bit OTP 29.0.5 conversion](https://github.com/erlang/otp/blob/OTP-29.0.5/erts/emulator/beam/big.c#L1924-L1944)
rounds each unsigned limb before adding. For example, 2⁶⁵ − 2049 converts to
2⁶⁵ there and to 2⁶⁵ − 4096 with single rounding. That can change a winner.
[OTP 29.1](https://github.com/erlang/otp/blob/OTP-29.1/erts/emulator/beam/big.c#L2411-L2528)
replaced the limb loop with a correctly rounded conversion.
Each node probes both halfway boundaries and a third control at module load.
Unknown profiles and 32-bit runtimes are unsupported. Keep workers on the
same build and runtime, including across OTP minor upgrades.

Rows with an integer outside i64, a float of magnitude at least 2¹⁰⁰⁰ or at
least 2²³ terms use immediate sorted OTP addition to preserve arbitrary
integers and errors before the next callback. Otherwise partial k has magnitude
at most k × 2¹⁰⁰⁰ by monotone rounding to an exactly representable bound.
If any integer score falls outside [−2¹²⁶, 2¹²⁶), the same Rust ordering
uses the VM numeric comparator and OTP subtracts the results. This leaves
room for every other integer difference in i128. Overflowing floating
differences raise during ranking.

The [ground reference](../packages/orbital_optimization/test/support/ranking_reference.ex)
checks both directions and feasibility. Complete campaign success, no-plan
and certificate outputs have frozen digests. Run the [two-worker replay](../packages/orbital_optimization/test/ranking_workers_test.exs)
with `tools/test --jobs 1 --only-changed orbital_optimization -- test/ranking_workers_test.exs --include integration`.
The test compares module and adapter identity and retries an unpublished result
after worker loss. Local search owns no checkpoint or persistence policy.

On an eight-core arm64 host with OTP 29.0.5, Elixir 1.20.4 and release Rust
1.100.0, 15 warm alternating pairs compared complete reports with the
original Elixir implementation. The synthetic cases stepped 8 or 32 zero
parameters by one. Every row returned the same 1, 8 or 64 named terms,
either all floats or alternating integers and floats. Feasibility rejected
generation indices congruent to 2 modulo 5. Across 24 cases the median
paired time ratio ranged from 0.716 to 0.972. This includes normalization
and report changes. The three-plan campaign fixture showed no measurable
end-to-end gain. Times are microseconds per call. Brackets show the 10th
and 90th percentiles of paired ratios.

| Case | Original median | New median | New / original | BEAM reductions | Process KiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| 17 × 1 float, feasible | 75.1 | 67.9 | 0.898 [0.887, 0.916] | 5480 → 3840 | 67 → 139 |
| 17 × 8 float, plain | 183.2 | 157.2 | 0.857 [0.843, 0.867] | 10154 → 5911 | 120 → 107 |
| 65 × 64 mixed, feasible | 5504.5 | 4067.3 | 0.737 [0.726, 0.752] | 256624 → 121769 | 727 → 311 |
| Campaign selection | 24931 | 24955 | 1.000 [0.987, 1.007] | 3930151 → 3930191 | 2850 → 2850 |

Memory samples are task process sizes after each timed loop. Heap sizing
and collection affect them and they exclude native allocations. At 17 × 1
float and 65 × 64 mixed, standalone scoring and ranking took 0.57 and
112.44 µs. Calling both bindings on prepared maps with all rows eligible
took 3.47 and 257.87 µs. The differences include tuple construction, map
traversal, scheduling, conversion and input layout. At the normal scheduler
limits, 256 terms with 32-byte names and 65 tied rows with 126-byte IDs
took 169 and 83 µs respectively at the 90th percentile of loop averages,
including input construction. These observations are local to this host.

Revert the LocalSearch switch before removing the adapter and workspace
registration. Rebuild Optimization, restart workers together and replay the
frozen cases. No persisted artifact conversion is required.

### Fixed-clock downlink service

[PassCapacity.build/5 and replay/3](../packages/orbital_link/README.md#fixed-clock-solver-boundary)
now use [orbital_link_pass](../crates/orbital_link_pass/src/lib.rs).
The first call verifies all grid epochs. A visibility crossing requests
one bulk response containing the new elevation probes for all brackets.
Closure crossings request another for all eligible clocks. Empty phases
need no call. Each immutable continuation belongs to that build only.
The callback still runs in its caller process with the original error
precedence. The adapter receives ordered observations, never solved edges.
Rust checks the complete bisection path and rejects missing or extra probes.
It retains the closing side, integrates net rates after each acquisition
and selects the slower clock on ties. The grid, refinements and number of
brackets determine memory use. Budget the product of samples and clocks
for rapidly alternating thresholds. No independent native worker pool runs.

Standalone callers own contact provenance, threshold sources and geometry.
The [vacuum radio](../crates/orbital_link_pass/src/radio.rs) uses the
free-space equation in [ITU-R P.525-5 §2.3](https://www.itu.int/dms_pubrec/itu-r/rec/p/R-REC-P.525-5-202411-I%21%21PDF-E.pdf).
The [independent range check](../crates/orbital_link_pass/tests/pass.rs)
inverts the linear power ratio and circular-pass geometry. For that
single crossing on each side of culmination, each time is within 1 ms
and the volume within two milliseconds times the winning bit rate.
No such bound applies to unresolved excursions. Test exact discrete
results and callback order. Match artifacts and binary64 results within
one build. Compare the [frozen Elixir solver](../packages/orbital_link/test/support/frozen_pass_solver.ex)
with the production path and run
`tools/test --jobs 1 --only-changed orbital_link -- test/pass_workers_test.exs --include integration`
to repeat the two-peer check.

The [worker test](../packages/orbital_link/test/pass_workers_test.exs)
matched local artifacts and IDs on two loopback peers, reversed publication,
rejected a mismatched build and an invalid adaptive probe, and repeated a
job after worker loss. This tests explicit retry on one host. It establishes
neither cross-host portability nor persistent recovery.

On arm64 with OTP 29 and two schedulers, 13 alternating warm pairs measured
full builds including callbacks, conversion and artifact hashing. Times
are medians with approximate 10th and 90th percentiles. Short cases used
100 builds per observation, three clocks, a 600 s contact, 10 s step and
1 ms tolerance. The [physical workload](../packages/orbital_bench/dev/physical_pass_capacity.exs)
used exact and interpolated orientation for the same 521 fleet contacts,
plus two polarized Gaussian radios with atmosphere at three resolutions
and both orientations. All outputs matched the pre-switch builds exactly.

| Build workload | Frozen Elixir | Ground with Rust |
| --- | ---: | ---: |
| Constant, µs | 77.24 (75.85–78.74) | 46.99 (46.52–47.83) |
| Circular, µs | 99.17 (97.80–100.07) | 70.38 (69.13–74.80) |
| Single mask crossing, µs | 94.22 (92.17–97.79) | 52.36 (51.15–53.93) |
| Atmospheric reference, ms | 1295 (1286–1299) | 1178 (1172–1184) |
| Fleet, ms | 1177 (1175–1192) | 1156 (1152–1227) |

Geometry dominated both physical batches. Replaying just the geometry
callbacks at the 51,612 reference and 55,544 fleet epochs took 1062 and
1239 ms. RF alone took 170 and 50 ms. These separate timings have different
allocation and collection costs and are not additive. The reference fell
from 52.46 to 48.89 million reductions and from 9.65 to 4.73 MB median
process memory after the batch. Fleet reductions fell from 54.97 to 52.03 million while
process memory rose from 7.74 to 7.94 MB. Fleet timing ranges overlap.
Snapshots include unused heap and omit native memory. Shared peak RSS
including profiling, stored geometry and both implementations was 908 MB.

Release Rust 1.100.0 took 4.72, 7.56 and 5.80 µs per standalone solve
respectively on the three short cases (13 batches of 2,000). With
constant samples already available, grid construction and native reduction
took 1.17 µs. The prepared 61-row normal NIF took 3.71 µs versus 8.21 µs
on dirty CPU. Including Elixir sample packing and result conversion with
a trivial provider took 6.97 µs. These different harnesses only estimate
boundary costs. Up to 256 cumulative observations and four clocks use
normal scheduling. At that limit with 1,020 alternating brackets, initial
and final calls took 21.79 and 4.88 µs median (194 and 94 µs maximum in
2,000 calls). Larger phases use dirty CPU. A 12,001-point constant grid
took 412 µs median over 200 calls.

To roll back, revert the ground switch and remove the binding, library,
registration and consumer together. Rebuild Link and restart matching
workers. Replay the frozen cases. Stored artifacts need no migration.

### Station capacity packing

[Contact allocation](../packages/orbital_contacts/README.md#reduced-station-capacity)
now calls the host library once for all eligible groups. The
[frozen Elixir implementation](../packages/orbital_contacts/test/support/frozen_packing.ex)
is test-only. Compare exact binary64 sums and decisions, including the
absolute 1e-9 admission allowance. Group reports retain OTP map enumeration,
which can depend on the runtime above 32 groups. Rows retain input order.
The [worker test](../packages/orbital_contacts/test/capacity_workers_test.exs)
checks matching modules and adapter bytes, reversed publication order,
invalid input and explicit replay after loss on two local BEAM peers.
It does not exercise cross-host transport or persistent recovery.

On an arm64 host with OTP 29 and two schedulers, 13 alternating warm pairs
compared the frozen and native paths. Times below are medians in microseconds
with approximate 10th to 90th percentiles in parentheses. Ratios are medians
of paired native / reference times. Packing includes grouping, conversion and
annotation. Scaled cases cycled through groups of one to eight rows, with
alternating rows at full capacity excluded. Reports used three overlapping
contacts per station with calendar overlay and contention.

| Work | Elixir | Native path | Ratio |
| --- | ---: | ---: | ---: |
| Pack 3 rows | 10.45 (10.28–10.67) | 7.73 (7.69–7.84) | 0.741 |
| Pack 900 rows | 2447 (2336–2522) | 1916 (1764–2096) | 0.811 |
| Pack 18,000 rows | 52830 (47946–56565) | 40688 (37396–42178) | 0.770 |
| Report, 1 station | 1306 (1297–1334) | 1313 (1302–1335) | 1.008 |
| Report, 12 stations | 14698 (14180–17286) | 14674 (14312–17089) | 1.007 |

Both report differences were smaller than reference variation. At 18,000
rows, median process reductions fell from 3.93 to 2.61 million. Process
memory snapshots were 36.7 and 35.3 MB. Peak RSS for the shared trial was
258 MB. Neither measure gives total allocation. Prepared NIF calls took
1.10, 181 and 3483 microseconds against 0.30, 48 and 1046 for standalone
release Rust. Subtraction estimates boundary and scheduling cost at about
10%, 7% and 6% of native-path packing time, including different harness costs.

Dirty CPU dispatch alone made three-row packing slower (13.15 against
10.19 microseconds). One group with at most eight members, eight IDs per
recommendation list and 128 bytes per ID now uses a normal scheduler.
At these limits 10,000 calls took 2 microseconds median and 33 maximum
on this host. Larger batches use dirty CPU scheduling.

To roll back, revert the production switch, then the adapter and library
registration together. Rebuild Contacts, restart workers on the same build
and replay the frozen cases and report fixtures. Artifacts need no migration.

### Directional wheel limits

The [downstream example](../examples/attitude_agility_consumer/src/main.rs)
builds a wheel model from physical inputs. It evaluates signed axes, a
declared limit, wheel bindings and numerical failure. Run
`CHECK_AGILITY_THUMB=1 tools/check_rust_consumers` and repeat with `--git`
to link the same batch without an allocator on Cortex-M4 and Cortex-M7.
The link probe uses no startup runtime. A reachable panic fails the link.
These are compiler checks only.

On an eight-core arm64 Darwin host with OTP 29 and Elixir 1.20, the
[detour cases](../packages/orbital_attitude/test/support/agility_cases.ex)
turn 90 degrees around a 10-degree exclusion in a 150-second window. Capture
the `:search` closure via `KeepOut.new!` instrumentation and run it with
the same arguments for each implementation. Tracing found 104 scalar calls
before and one batch after. The middle column uses the new route grouping
and deferred margins with scalar limits to separate the two effects.
Times include candidate construction and result conversion. Each cell gives
the median microseconds per search and the second through twelfth ordered
observations from 13 alternating rounds of 100 warm searches.

| Array | Original | Deferred margins, scalar | Batched |
| --- | ---: | ---: | ---: |
| Orthogonal triad | 371 (369–374) | 343 (340–345) | 336 (331–340) |
| Six-wheel pseudoinverse | 444 (442–447) | 360 (359–362) | 335 (332–339) |
| Six-wheel minimax | 608 (587–614) | 441 (439–451) | 339 (334–353) |

Paired direct transitions took 19–22 µs with overlapping sample ranges.
These measurements apply to the specified search. They do not estimate
general planning time. BEAM process memory increases across one search
after garbage collection were 68/130, 86/130 and 156/131 kB respectively
(original/batched). Batching holds candidate directions together. These
snapshots depend on heap growth and exclude temporary native vectors.
Two local loopback workers reproduced the ordered plans and refusal,
including an explicit retry after rejecting a mismatched build. Run
`tools/test --jobs 1 --only-changed orbital_attitude -- test/agility_workers_test.exs --include integration`
to repeat the worker check.

The [ground adapter](../packages/orbital_attitude/native/dynamics/src/agility.rs)
decodes prepared terms once per search. [Motion](../packages/orbital_attitude/README.md#directional-wheel-limits)
still owns preparation, dependent directional phases and
route selection. To roll back the search, restore scalar `Motion.leg_limits`
for each candidate on all workers and replay with matching builds. No
prepared model or artifact format changed.

### Stored wheel envelopes

[Motion.Envelope](../packages/orbital_attitude/lib/orbital/attitude/motion/envelope.ex)
submits a prepared vehicle and body-frame phases to the
[adapter](../packages/orbital_attitude/native/dynamics/src/envelope.rs).
The [host solver](../crates/orbital_attitude_envelope/src/lib.rs) reuses
scratch for projected intervals, motor constraints and the acceleration
hull. [Portable reductions](../crates/orbital_attitude_agility/src/envelope.rs)
retain strict first-binding comparisons. Branch order, endpoint tolerances,
refusal reasons and saved-command diagnostics follow the ground reference.

For the [ground cases](../packages/orbital_attitude/test/support/agility_cases.ex),
use 0.04 N m s on wheel one, a 0.00001 N m body-Z disturbance, a 150 s gap
and the same 90° detour as above. The search closure includes preparation
of 104 legs, one dirty CPU call, conversion, route checks and winning
evidence. Direct transitions omit the exclusion. Small single phases with
at most eight direct rows run on a normal scheduler after bounded input
checks. Scheduling even these on dirty CPU increased triad direct time
from 71 to 77 µs in the initial paired run. Minimax always uses dirty CPU.

On arm64 Darwin with OTP 29, Elixir 1.20 and Rust 1.100.0, 13 alternating
warm rounds gave these microseconds per call (median and second through
twelfth ordered samples, 30 searches or 300 direct transitions per round).

| Array | Elixir search | Batched search | Elixir direct | Native direct |
| --- | ---: | ---: | ---: | ---: |
| Triad | 719 (717–767) | 453 (445–468) | 70.8 (70.5–71.4) | 67.5 (67.2–68.0) |
| Six-wheel pseudoinverse | 1046 (1040–1064) | 498 (476–510) | 75.2 (74.7–75.6) | 71.4 (70.9–72.2) |
| Six-wheel minimax | 3520 (3489–3586) | 597 (580–608) | 104.0 (103.2–106.9) | 93.3 (91.4–100.2) |

The isolated 104-phase batches, including model decoding and result
conversion, took 397/55, 731/71 and 3289/177 µs (Elixir/native). The
standalone release triad solving repeated 90° Z rotations took 148 ns per
phase at this batch size with caller-owned output. This smaller workload
excludes ground conversion and route checks.

Batching holds more terms at once. BEAM process memory increases across
one search after initial garbage collection were 62/259, 102/198 and
171/206 kB respectively (Elixir/native). These heap snapshots exclude
temporary Rust storage. The native output buffer uses two doubles per
wheel per phase in addition to limits and scratch. The candidate scan is
quadratic in motor rows in the worst case. These results describe the
tested arrays only.

The [frozen cases](../packages/orbital_attitude/test/envelope_test.exs)
require exact terms on the matched profile. Compare discrete decisions
exactly on separated cases across profiles, allowing 1e-12 absolute plus
1e-12 relative error in continuous values. Recheck threshold cases on
matching math builds. The worker test above also covers stored momentum,
disturbance, rejected plans and a retry on a second loopback peer.

To roll back, restore the Elixir phase solver and per-route leg construction
together, rebuild the adapter and restart workers on matching versions.
Replay the frozen plans. Prepared models and artifacts need no migration.

### Fixed-axis slews

The [host library](../crates/orbital_attitude_slew/src/lib.rs) builds bounded
transitions and checks fixed angular constraints. The [consumer](../examples/attitude_slew_consumer/README.md)
specifies units, mount, roll and unsupported inputs. The primary direction
and projected secondary follow the [two-vector frame convention](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/IDL/req/frames.html#Two-Vector%20Frames).
The phase emitter retains separate scalar sine and cosine, repeated
normalization, exact half-turn sign and the ground clock's operation order.
For planning use `Transition::at_epoch` and its named degree sample. For
tracking pass `Transition::reference_at` directly to `Demand::Track`. The
slew crate depends on control only in tests. Both use portable rotation.
The [vehicle contract](rust_interface_proposal.md#one-vehicle-description-separate-policies-and-state)
separates ordered hardware from allocation. Use `WheelPlan::BodyTriad` for
+X, +Y, +Z with supplied inertial momentum. Use `WheelPlan::Array` with
initial axial momenta and validated fixed rows for three or more wheels.
Both require flat motors and rest endpoints. Agility's `prepare_into`
uses caller buffers. Stored sizing owns envelope tables and borrows motor
labels once per plan. Compare the [ground detours](../crates/orbital_attitude_slew/tests/arrays.rs)
with `cargo test --locked --offline -p orbital_attitude_slew --test arrays`.

Static checks evaluate the endpoints and both stationary angles of
A + B cos θ + C sin θ. Direct arcs admit zero margin. Candidates require
at least 1e-8 degrees. A violation within 1e-10 degrees is unresolved.

The [ground adapter](../packages/orbital_attitude/native/dynamics/src/slew.rs)
uses one fixed-size call per direct build, one batch per static arc check
and one dirty CPU search for 104 candidate legs. Wheel refusal skips
later errors on that route. Mixed providers and rigid-body vetoes retain
ordered Elixir search and batched wheel sizing. Elixir owns validation,
park and wait policy, callback ordering, report assembly and retry.
The [frozen outputs](../packages/orbital_attitude/test/slew_test.exs)
and [independent integration](../crates/orbital_attitude_slew/tests/motion.rs)
check the switch. Require exact terms on matched arm64 Darwin builds.
Across math profiles use 1e-12 absolute plus 1e-12 relative for continuous
values and exact discrete outcomes on separated cases. Recheck boundary
cases on matching builds. Run the loopback worker command in
[directional wheel limits](#directional-wheel-limits) for build mismatch,
explicit retry and reversed reply order.

On arm64 Darwin with OTP 29, Elixir 1.20 and Rust 1.100.0, alternate the
original and current Motion, Arc and Search modules on the same runtime.
Use [the 90° cases](../packages/orbital_attitude/test/support/agility_cases.ex)
with 150 s available, 4°/s and 1°/s² caps, 1 s settling and a 10° cone.
Stored arrays start at 0.04 N m s on wheel one with 1e-5 N m body-Z
disturbance. Direct omits the cone. Search captures the instrumented
closure including packing, decoding and result conversion. Full includes
the complete obstructed transition. Each cell gives median µs and the
second through twelfth sorted observations of 13 warm rounds, 300 direct
or 50 search or full calls per round.

| Vehicle | Call | Original µs | Native µs | Process growth in bytes, original / native |
| --- | --- | ---: | ---: | ---: |
| Declared | direct | 12.5 (12.3–12.8) | 4.1 (3.9–4.4) | 18320 / 400 |
| Declared | search | 223.1 (221.0–227.4) | 21.1 (19.3–22.2) | 334440 / 304 |
| Declared | full | 253.7 (247.2–261.0) | 48.8 (42.0–58.6) | 349464 / 9296 |
| Triad | direct | 17.1 (16.6–18.9) | 10.2 (9.9–10.7) | 22592 / 7104 |
| Triad | search | 307.7 (297.8–321.4) | 30.4 (29.9–33.7) | 334808 / 1488 |
| Triad | full | 365.0 (351.2–397.4) | 79.7 (75.8–86.1) | 540784 / 23904 |
| Pseudoinverse | direct | 18.5 (18.2–19.3) | 11.8 (11.2–12.3) | 24000 / 8528 |
| Pseudoinverse | search | 311.4 (301.9–323.8) | 29.5 (27.2–34.6) | 330344 / 2640 |
| Pseudoinverse | full | 364.4 (359.6–376.1) | 81.4 (79.8–87.6) | 338440 / 27200 |
| Minimax | direct | 20.1 (19.9–20.7) | 12.9 (12.5–14.2) | 27072 / 11600 |
| Minimax | search | 317.8 (306.5–341.0) | 39.6 (38.2–45.5) | 333320 / 5616 |
| Minimax | full | 372.2 (357.8–386.3) | 94.1 (85.4–105.2) | 513248 / 36208 |
| Stored triad | direct | 63.9 (62.1–69.6) | 57.3 (56.5–61.0) | 87920 / 72416 |
| Stored triad | search | 434.4 (419.3–448.7) | 52.2 (50.5–60.6) | 321992 / 320 |
| Stored triad | full | 576.5 (553.7–597.1) | 196.8 (189.6–206.3) | 362216 / 137840 |
| Stored pseudoinverse | direct | 64.9 (64.0–69.6) | 58.7 (56.6–60.2) | 89392 / 196032 |
| Stored pseudoinverse | search | 465.4 (438.1–484.0) | 65.6 (64.3–68.8) | 326600 / 320 |
| Stored pseudoinverse | full | 604.5 (579.1–638.0) | 214.5 (207.9–228.7) | 327512 / 339016 |
| Stored minimax | direct | 89.9 (88.1–92.2) | 85.3 (79.7–90.0) | 93584 / 78080 |
| Stored minimax | search | 580.6 (560.8–615.8) | 188.7 (186.0–197.5) | 622040 / 320 |
| Stored minimax | full | 754.1 (741.2–770.1) | 355.2 (345.1–384.4) | 331560 / 147152 |

Process growth is the median change in process memory across a call
following garbage collection. Heap growth varies with live terms and
excludes temporary native storage. Stored search holds 104 sets of wheel
margins plus envelope scratch and copies the margins for viable legs.
Rechecking stored pseudoinverse direct calls in 13 fresh processes gave
52,472 / 32,176 bytes growth and 20,696 / 7,904 after another collection.
Both outputs occupied 1,083 flat words. The higher native reading in the
table depends on heap history.

The [scheduler repair case](../packages/orbital_mission_analysis/test/orbital/mission_analysis/attitude/scheduler_test.exs)
with detours enabled took 2605 (2535–2732) µs before and 1878 (1789–1995)
µs after, ten calls per round with identical reports. A separate release
Cargo caller used the same declared limits and arc. Direct emission took
477 (474–556) ns, one obstructed clearance 131 (129–131) ns and a full
40-route search 19.74 (19.53–19.83) µs. Each round ran 30,000 direct,
100,000 clearance or 1,000 search calls. A phase occupied 128 bytes,
a leg 200 and the transition header 296, excluding owned buffers.

To roll back, restore the Elixir phase emitter, arc checks and search
together, rebuild the dynamics adapter, restart matching workers and
replay the frozen cases. Distributed model and artifact formats are unchanged.

### Solar generation

The [solar consumer](../examples/solar_array_consumer/README.md) uses
`orbital_mission_analysis_solar` with the astronomy layer's public
`orbital_trajectory` disk geometry. The package path in `packages.exs` is
`orbital_mission_analysis → orbital_events → orbital_astro`, the owner of
`orbital_trajectory`. Use [the standalone instructions](#use-from-another-cargo-project)
with the solar crate name. The example uses synthetic positions. A propagated
trajectory can supply the same vectors within its interpolation span.

1. Choose one epoch, time scale and inertial frame. Split the timeline at
   every declared change, including contact boundaries. Prepare `Array::new`
   with body radius in km and 1–32 unit body normals, physical areas in m²
   and effective areas after rating. Select fixed W/m² or supply the
   reference distance in km for inverse-square scaling. Select `Rated`
   for panel efficiency and optional terminal clipping or `Regulated`
   for supplied string layouts and temperature sources.
2. For each contiguous half-open interval [a,b) in elapsed seconds, supply
   a `Sample` at exactly `a + (b - a) / 2`. Supply spacecraft position in km,
   body-to-inertial Hamilton quaternion in wxyz order, body-centred Sun
   direction and, for finite disks or distance scaling, Sun position in km.
   Use the same origin for both positions. The cylinder test always uses
   the supplied geocentric direction. Finite disks and distance scaling
   use the spacecraft-to-Sun ray for incidence. Supply node temperatures
   in K at the sampled operating point. No interpolation or feedback is implicit.
3. Call `Array::replay` for ordered results or `evaluate` for a point with
   optional panel and operating-point evidence. Positive W means generation
   on the bus after conversion. Subtract loads once before battery evolution.
   Signed bus Wh are net W times duration divided by 3600, before battery
   efficiencies. One Wh is 3600 J. Other resource states such as fractional
   SOC, kelvin and recorder bits with net bit/s remain with their own solvers.
4. Use only the successful prefix. A stop carries the zero-based row, start
   time and typed reason. Missing forcing, unresolved depth, an unrepresentable
   midpoint and cell envelope violations are unknown. Bad geometry or clocks
   are invalid. Power outside 0–10¹² W is infeasible. Generation is stateless
   across intervals. Correct the first failed input and restart there,
   retaining the consumer's state at that edge.

The rated model sums in panel order. Without a limit, bus efficiency
multiplies each panel term. With a limit, clip total terminal power before
bus conversion.

**Regulated inputs.** Pass `Conversion::Regulated(electrical::Config)` to
`Array::new`. All strings share one post-life `CellReference` and `Optics`.
For each `ChannelConfig`, select `Regulation::Fixed { bus_v }` with unity
tracking or `Tracking { min_v, max_v, efficiency }` with a nonempty window.
The search keeps the first maximum between blocking and bypass knees.
Tracking, input power and current limits, conversion and output clipping
follow in order. An absent limit uses the ground ceiling of 10¹⁵ W or A.

Each `StringConfig` names its zero-based panel, parallel count, ordered
`BypassGroup` values and one temperature source. Use `Temperature::Fixed { kelvin }`
or `Temperature::Node(i)` indexing `Sample::temperatures_k`. Supply the
harness in ohms and the cell's series resistance separately. For one group
Rust adds the cell count times the cell resistance to the harness. For
multiple groups, only conducting cells contribute series drops. Rust
preserves the declared groups even when their transmission factors match.
The high-level API now uses a common cell resistance and unity fixed-bus
tracking, matching the ground configuration.

The [ASHRAE modifier](https://pvpmc.sandia.gov/modeling-guide/1-weather-design-inputs/shading-soiling-and-reflection-losses/incident-angle-reflection-losses/ashrae-iam-model/)
gives projected irradiance G max((1 + b) cos θ − b, 0) before transmission.
In the [single-diode equation](https://pvpmc.sandia.gov/modeling-guide/2-dc-module-iv/single-diode-equivalent-circuit-models/)
the modified ideality voltage is per cell. It scales with absolute temperature.
Photocurrent scales with irradiance and shunt conductance scales the same
way, as in [De Soto et al. (2006)](https://pvpmc.sandia.gov/modeling-guide/2-dc-module-iv/single-diode-equivalent-circuit-models/de-soto-five-parameter-module-model/).
Here linear temperature slopes give IL and Voc at reference irradiance.
The open-circuit condition gives I₀ = (IL − Voc/Rsh) / (exp(Voc/a) − 1).

**Conditioned inputs.** The optional platform already has validated junction
values at operating temperature and folded series terms. Its regulated
path passes `OperatingChannel` values to `Prepared::from_operating`. Its
direct bus passes flattened `OperatingString` values to `Direct::from_operating`
and uses the [joint voltage solve](#direct-bus-replay). Both constructors
trust their inputs. Neither translates them again. Shadow processing reuses
the junction while `Strings::regroup` recomputes resistance from the original
harness and cell values after the adapter collapses uniformly lit copies.

**Ground switch.** Mix builds the solar adapter. The ordered point API
`SolarArray.evaluate_many/2` includes the first failure and accepts repeated
epochs. It packs at most 512 samples per dirty CPU call from built-in fixed
or cached environments. The finite-Sun evidence check retains independent
occultation and frozen disk references. A certified fixed-panel route
refinement uses watts directly in the existing transfer fold. The initial
zero-duration battery check, arbitrary providers, tracking callbacks,
uncertified grids, active work budgets, direct battery bus, articulated
panels, structural scenes and full mismatch evidence keep their original
scalar or optional platform paths. OTP still selects ratings and providers,
finds events and owns persistence, retry and reports.

**Separate extraction.** The optional platform retains ABI 11, handle decoding,
drives and direct bus report encoding. The [power loop](#power-loop)
orders fixed-array regulated steps. It reuses the same flux,
panel conversion, string field and channel kernels. Rebuild it before use.
The ground and host tests require exact discrete results and same-build
agreement. Across math profiles compare watts at 1e-12 relative or 1e-9 W
absolute and curve quantities at 1e-9 absolute. These models provide no
hardware validation. Roll back ground dispatch by returning the reference
check to scalar evaluation and removing the route batch gate. Revert the
platform extraction and its dependency registration together for a native
regression. Rebuild on every worker before resuming a compatible study.

**Checks and measurements.** Compare the [frozen cases](../packages/orbital_mission_analysis/test/orbital/mission_analysis/resource/solar_batch_test.exs)
with the scalar API. Run the [worker test](../packages/orbital_mission_analysis/test/orbital/mission_analysis/resource/solar_workers_test.exs)
with `tools/test --jobs 1 --only-changed orbital_mission_analysis -- --include integration test/orbital/mission_analysis/resource/solar_workers_test.exs`.
It compares complete ordered rows on two loopback nodes, swaps placement,
rejects a build mismatch and retries after loss of a worker. This covers
local distribution only. It does not measure multi-host throughput.

On an Apple M1 Pro with OTP 29 and Elixir 1.20.4, seven warm trials gave
these medians in milliseconds. Each trial started with the same prepared
session and sampled states. Rated cases use four orthogonal or opposed
panels and a finite disk. The electrical case tracks two series groups
at transmissions 1 and 0.18 with a supplied 301 K node. The batch column
includes environment lookup, packing, the adapter and report decoding.
Packing and adapter timings are separate trials, so they need not sum to
the batch time.

| Inputs | Scalar range (median) | Batch range (median) | Pack | Adapter | Packed in / out, bytes |
| --- | --- | --- | --- | --- | --- |
| 2,880 rated | 14.57–14.84 (14.72) | 7.64–8.31 (7.82) | 3.01 | 0.92 | 345600 / 737280 |
| 20,160 rated | 108.99–117.17 (112.10) | 96.86–101.29 (98.60) | 35.91 | 6.18 | 2419200 / 5160960 |
| 512 electrical | 19.19–19.60 (19.33) | 3.81–4.00 (3.94) | 0.56 | 2.93 | 65536 / 65536 |

Maximum observed process memory after calls, scalar then batch, was
9.59 / 10.62 MB, 68.23 / 45.44 MB and 1.83 / 2.20 MB respectively.
These snapshots include live inputs and results. Peak RSS for the entire
benchmark VM was 408 MB. Separate five-run platform trials before and
after extraction gave median 1.304 and 1.356 s (ranges 1.301–1.306
and 1.345–1.389 s). The whole imaging workload includes planning and
reporting. To isolate the kernel, eight paired trials alternated the two
platform libraries in one VM. Complete reports matched exactly. The
`battery_kernel` stage took 11.88–12.37 ms (median 12.05) before and
11.73–13.43 ms (median 12.14) after. The whole workload took 1.319–1.412 s
(median 1.336) before and 1.321–1.393 s (median 1.334) after. No platform
speedup is claimed.

Eight paired trials alternated the order of the original and batched
callers in one VM. Complete reports matched exactly. The imaging route
took 956–998 ms (median 967) before and 952–1,077 ms (median 962) after.
Its local battery replay stage took 7.45–8.36 ms (median 7.68) before
and 6.47–17.26 ms (median 6.81) after, with 27 solar batches per run.
The finite-Sun check took 51.35–60.42 ms (median 53.86) before and
52.29–59.54 ms (median 53.06) after. The whole caller ranges overlap.

### Combined resource replay

The [external application](../examples/resource_replay_consumer/README.md)
runs a regulated string, converter pack, two insulated nodes, thermostat and
simultaneous recorder traffic. The clock is elapsed TAI seconds from J2000.
On the supplied 10 s grid, nominal service ends at 108 bits. Eclipse at
40 s first violates SOC reserve at the 70 s endpoint. Lowering the operating
ceiling instead gives a dense thermal crossing at about 56.028 s. Reserving
4 bit/s against 3 bit/s of input and 8 initial bits produces a shortfall
at 8 s and a −2 bit margin on [0, 10). Each case starts from the same
physical state. This verifies the supplied forcing, without predicting
an orbit or commanding a drive.

[Electrothermal advance](../crates/orbital_mission_analysis_electrothermal/src/lib.rs)
takes the existing power cursor and generator, network and state, matching
rows and an optional cell node. Supply mode demand **excluding** heaters.
Use `Supplied` for measured bus watts or prepare array samples at the midpoint
with starting string temperatures. A linked node supplies starting cell
temperature instead of a fixed value. Preview holds heater draw through the
row. The electrical proposal gives signed joules. Add the corresponding
watts after heater contributions, preserving arithmetic order, then commit
power only when the network accepts. The energy store has no cell heat model.
A stop retains the component error, global index and start. Retry from
unchanged progress, generator and thermal state on the same grid. Staged
recorder rows become visible only through that prefix. The standalone
[tests](../examples/resource_replay_consumer/src/tests.rs) include the 500 J
heater balance and show why splitting a row can change the result.

**Ground dispatch.** The ordinary resource runner batches declared energy
and fixed-temperature converter pairs with heater demand, plus converters
with a temperature and heat link. Mix builds a single mandatory
[resource binding](../packages/orbital_mission_analysis/native/resource/src/lib.rs)
for the independent and paired calls. OTP still validates and charges
each consumed row twice for a pair, visits providers in order and publishes
evidence and checkpoints. Thermal preparation requires room for the whole
2–128 row segment chunk. Standalone battery preparation can admit a 16–64
row prefix across segments. Recorder preparation uses 8–128 row chunks,
can prepare beyond an early stop and retains compact steady reuse. Keep
these policies separate pending a decision on speculative work under
hard planning budgets.

Mission Analysis keeps the scalar oracle for provider-dependent cell
feedback, surface illumination, electrical string callbacks and drive
history. These need ordered geometry and admission. Analytic ties, short
tails, unresolved inputs, planning work caps and the first rejected row
keep their scalar paths. Independent heater batches can still feed a scalar
battery. The [direct bus](#direct-bus-replay) solves jointly with the array curve.
Ageing factors, bounds and screening policy remain with the ground models.
The optional platform delegates [screened replay](#screened-replay)
separately. Its joint motion remains local.
For rollback, disable paired preparation, keeping the separate thermal
batch for independent inputs and scalar paired steps for cell heat.
Rebuild matched bindings on every worker. No artifact migration is needed.

Run the [ground comparisons](../packages/orbital_mission_analysis/test/resource_replay_test.exs)
with the public planner check from the repository root.

```sh
tools/test --jobs 1 --only-changed orbital_mission_analysis -- --include integration \
  test/resource_replay_test.exs test/orbital/mission_analysis/resource/runner_test.exs
```

The independent Elixir solar and cell-feedback steps supplied the frozen
[edge values](../examples/resource_replay_consumer/src/reference.txt).
The hot and delivery cases share nominal electrical forcing. All 40 rows
matched on this host for generation, SOC, polarization, cumulative cell
heat, temperature, latch and stored bits. Compare continuous values across
builds with 1e−12 absolute plus 1e−12 relative tolerance, allowing 1e−9 W
absolute for generation. Compare discrete results exactly. Local scalar and
batch reports matched byte for byte on one build. Two loopback BEAM peers
swapped placement and publication order and retried a lost result. Each
used a local lease bank. These checks cover report identity, dispatch and
charging, not network transport, shared fleet throughput or physical
multi-host failure.

#### Combined measurements

On an eight-core arm64 host, OTP 29.0.5, Elixir 1.20.4 and release Rust
1.100.0, the following are elapsed milliseconds for 180 ten-second holds,
including recorder and reporting. Each cell gives median (range) over 13
alternating pairs in one VM. Prior dispatch used the independent thermal
batch and scalar battery for heater-only pairs, scalar steps for linked
cells. Enabled dispatch used the shared binding. Solar feedback remained
scalar in both runs.

| Pair | Compact prior | Compact enabled | Detailed prior | Detailed enabled |
| --- | --- | --- | --- | --- |
| Energy | 2.79 (2.77–2.98) | 2.62 (2.58–2.82) | 3.06 (2.96–3.21) | 2.95 (2.84–3.29) |
| Fixed pack | 4.00 (3.88–4.35) | 3.07 (3.01–3.28) | 4.20 (4.13–4.62) | 3.36 (3.26–3.56) |
| Linked pack | 6.63 (6.42–7.13) | 3.21 (3.09–3.52) | 5.93 (5.86–5.99) | 3.35 (3.28–3.65) |
| Solar feedback | 15.35 (15.28–15.75) | 15.40 (15.20–15.80) | 19.47 (19.26–19.74) | 19.43 (19.19–19.76) |

Separate fixture preparation medians were 13–58 µs and one pass of 180
state callbacks took 39–58 µs. VM peak RSS was 122.7 MB. Median compact
linked process snapshots grew from 165 to 691 kB, while detailed snapshots
were about 2.93 MB in both runs. These are heap snapshots after replay.
The 1,440-row independent thermal median was 12.27 ms before adding the
exchange option, 12.35 ms after it and 12.51 ms after binding consolidation,
with overlapping ranges.

In a separate release caller, 21 sets of 100 warm runs with allocation
counting gave 8.17 µs per nominal row (7.98–13.96), including setup and
history, with 138 allocations per ten-row run. Peak RSS was 2.47 MB.
One linked pack step took 3.21 µs median and 13 allocations including
thermal state cloning for trial reset. A missing heat row stopped in
0.64 µs with five allocations. Power alone took 0.37 µs for the pack and
0.06 µs for the store. Independent thermal replay took 2.69 µs and a
heater with the store 1.47 µs. Isolated probes differ in forcing and
solver work and cannot be added to predict whole-run cost.

### Reflector and stationary holds

The [external example](../examples/platform_illumination_consumer/README.md)
uses the same Earth-centred UTC orbit for two independent calculations.
These libraries extract existing optional Rust paths. Elixir still prepares
missions, places work, charges budgets, publishes evidence and retries jobs.

- `orbital_reflector_illumination` evaluates a flat mirror with a cylindrical
  Earth shadow. The overlap is the integral of the smaller projected site
  and solar image chords for bias on one axis. Power uses the bisector
  cosine and prescribed reflectivity and transmission. The power replay's
  finite Sun and foreground checks remain separate. A missing or degenerate
  tracking prior leaves two margins unknown. The solar horizon is strict.
- `search::Batch` borrows a trajectory source and shares a finite observation
  allowance across pairs. A group audits its own source keys and margin
  checks, then probes endpoints separately. Retry a refused pair from the
  beginning with a fresh allowance. Refinement cannot guarantee detection
  of events between checks. Supply ordered spans and use certified interiors
  only with the same model and tracking lookback. Interval screens require
  conservative acceleration and angular rate bounds. Sizing uses ranked
  reference arcs and fixed-frame samples on their local clock.
- `orbital_mission_analysis_mesh` merges mandatory edges with phase-relative
  ticks for every platform resource replay. Edges survive unrepresentable
  midpoints. `orbital_mission_analysis_hold` repeats both rotations and the
  prescribed wheel allocation each tick. Its separate limb test uses the
  supplied reconstruction and UTC anchors. Ambiguous ticks go back to the
  scalar checker, which owns the final evidence.

Build both optional libraries explicitly and load matching binaries on each
worker. Without them the ground callers use their scalar implementations.

```sh
packages/orbital_reflector/native/illumination/build
packages/orbital_mission_analysis/native/platform/build
export ORBITAL_TEST_ILLUMINATION_NIF="$PWD/packages/orbital_reflector/native/illumination/target/release/liborbital_illumination"
export ORBITAL_TEST_PLATFORM_NIF="$PWD/packages/orbital_mission_analysis/native/platform/target/release/liborbital_platform"
tools/test --jobs 1 --only-changed orbital_mission_reference -- --include integration test/orbital/mission_reference/opportunity/illumination_batch_test.exs test/orbital/mission_reference/native_battery_test.exs test/illumination_sizing_test.exs
```

ABI 9 retains big-endian indexed rows and search framing. ABI 11 retains
native-endian mesh and limb inputs, first refusal and tie tags. Compare
discrete decisions and same-build bytes exactly. Across math profiles use
1e-12 absolute plus 1e-12 relative for geometry and energy, and 1e-9 s for
times. To roll back either optional switch, restore its adapter, dependency
registrations and lock together, then rebuild and restart all workers.
Restore the holds before removing their mesh dependency.

### Power loop

The [host library](../crates/orbital_mission_analysis_power_loop/src/lib.rs)
combines a `Generation<I>` with a `Storage` using static dispatch. The
[downstream example](../examples/power_loop_consumer/README.md) uses the
rated and regulated versions of `solar::Array`, a `Store` and a `Pack`, then
replaces both models with a metered supply and a lossless capacitor.
The loop takes typed inputs and uses no trajectory handle or thermal solver.

1. Declare an epoch, scale and inertial frame. Split contiguous half-open
   spans in elapsed seconds at changes in forcing. Use the original boundaries
   on restart. Construct a [solar array](#solar-generation) and a
   [store or pack](#regulated-battery-replay) once. Use `Replay::new` with
   the starting electrical state. For a prepared history call `replay` with
   an iterator. Its observer receives the global index, span, generation
   reading and battery step for each committed interval. Save the steps
   needed for charge history and first-event margins. The loop retains no rows.
2. For feedback, preview heater watts at the start. Include that draw once
   in `load_w` alongside mode demand. Supply separate `phase_w`, starting
   battery and string temperatures in K, and geometry at
   `start_s + (end_s - start_s) / 2`. Positive bus generation supplies loads.
   Positive (generation − mode including heaters) − phase charges storage.
   Ratings apply before efficiency. Positive pack current discharges.
3. Call `propose`. Use the candidate's signed interval `heat_j()` divided
   by its positive duration in seconds for cell heat in W. An energy-only
   model returns `None` for unmodelled heat. Advance the thermal model
   from its original state. Commit both candidates on success. On failure,
   discard the candidates and retry at that edge. The electrical proposal
   borrows its cursor and generator exclusively. A custom generator may
   change scratch during evaluation and must defer durable changes to commit.
4. The loop checks finite positive duration and adjacency, then a resolvable
   midpoint, generation, and storage in that order. Model errors retain
   their types. Missing forcing, invalid values and solver failures stop
   before the rejected row. Physical limit violations advance the built-in
   models. Read `progress().evidence` for the first index and offset per
   check, including circuit capability mode. Add each offset to the
   interval start once. `progress().completed` is the next index. Continue
   on the cursor or call `Replay::resume` with its progress, the same model
   and matching generator state. Preserve any thermal latches separately.

**Optional ground caller.** This extracts existing Rust. ABI 11 uses
the same traversal for rated and regulated generation with either store.
The [adapter](../packages/orbital_mission_analysis/native/platform/src/power.rs)
uses the shared supported-step checks for scalar handback. OTP retains
admission, evidence, retries and worker placement.

### Screened replay

[NativeThermal](../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/native_thermal.ex)
passes a complete segment to the [compact replay](../crates/orbital_mission_analysis_electrothermal/src/screened.rs).
Use the original mesh and skip the committed intervals. Supply the left-edge
temperatures, latches, heater joules, storage state and existing reserve
excursion flag. Fold emission into the node once, then sample absorbed
solar, albedo, infrared and background heat at each midpoint. A linked
cell contributes candidate heat before screening. The simple energy store
is checked after screening. Only accepted rows update published evidence.
A continuing reserve excursion relaxes the reserve guard until recovery.
The zero floor and rate limits still apply.

Keep the evidence accumulator local. Missing geometry or conversion rejects
the batch. A dense crossing, integration failure, unresolved midpoint or
battery refusal returns the committed prefix with its distinct stop reason.
Resume with the returned outside seconds in the matching bound slots. The
[restart example](../examples/platform_illumination_consumer/src/screened.rs)
also checks a thermal rejection after the circuit proposal. To roll this
switch back, restore the previous thermal adapter, its circuit update,
registrations and locks together. The orbit generator can remain in use.
Rebuild ABI 11 and restart every worker with the same library.

### Orbit generation

The [UTC example](../examples/platform_illumination_consumer/src/generation.rs)
pairs a moving panel with a store on a shared mesh. Bind a trajectory
with both Sun and orbit coverage. Pass source then occulter radii in km.
[Phase](../crates/orbital_attitude_phase/src/lib.rs) rotates body normals
only strictly inside translated command edges. The three normalizations
match the ground product, pointing and body rotation. With no command,
supply inertial normals and the fixed receiver frame.

Use [Panels](../crates/orbital_mission_analysis_solar/src/orbit.rs) for rated
power or pass it with conditioned strings to `Regulated::new`. Preflight
`covered` only for clear batches. Feed the generator to `Replay::replay`
with unit input. Keep state local until the call returns. Shaded lookup,
rotation or wiring failure (`Abort`) discards the entire batch. A conversion
failure or clear lookup failure (`SolarInput`) keeps the accepted prefix.
A rejected candidate contributes no shadow seconds or partial cells.
The [shadow grid](../crates/orbital_mission_analysis_solar/src/shadow/clearance.rs)
takes inclusive position balls enclosing the same orbit reconstruction.
Supply no balls for exact lookup. Separation can certify clearance only.
Endpoints, bisection and charging remain in the ground search.

Build and exercise the optional caller, including reversed placement and
explicit retry on two local BEAM peers, from the repository root.

```sh
packages/orbital_mission_analysis/native/platform/build
export ORBITAL_TEST_PLATFORM_NIF="$PWD/packages/orbital_mission_analysis/native/platform/target/release/liborbital_platform"
tools/test --jobs 1 --only-changed orbital_mission_reference -- --include integration test/orbital/mission_reference/native_battery_test.exs test/orbital/mission_reference/native_battery_bus_test.exs
```

To roll back just the platform switch, restore its prior traversal,
adapter dependency, lock and selection entries together. Rebuild and
restart all workers on a matching revision. No wire or artifact migration
is required.

#### Direct bus replay

The [standalone example](../examples/platform_illumination_consumer/src/bus.rs)
couples a solar string and a Thevenin pack at one voltage. Construct
[`power_loop::direct::Bus`](../crates/orbital_mission_analysis_power_loop/src/direct.rs)
with a validated pack, temperature in K, total demand in W and sheddable
group powers in disconnection order. Use `point` or `advance` with a field
from `electrical::Direct::field`. Positive cell current discharges. The
solver follows the first rising power balance crossing in increasing
current order. It tries the next group only when the remaining demand
is infeasible. At shortfall, `point` reports the best attainable power
and `advance` refuses the interval.

For [trajectory replay](../crates/orbital_mission_analysis_power_loop/src/direct/replay.rs),
pass a mesh, an [orbit sampler](../crates/orbital_mission_analysis_solar/src/orbit/direct.rs)
and starting progress to `Bus::replay`. Each midpoint field stays fixed
through the cell's regime changes. Voltage extrema sample piece boundaries.
Restart on the original ticks with the returned progress and shadow seconds.
Reset the latch at a new load segment and preserve cumulative shed Wh.
A missing midpoint, field construction failure or battery refusal leaves
the accepted prefix. Geometry, rotation and wiring errors discard the
entire batch even without shade. Keep observer output private until success.

This extracts the existing optional ABI 11 solver. NativeBattery owns
admission, segment resets, charging, scalar recovery and reporting.
Compare same-build deterministic reports byte for byte. Across profiles
require exact decisions and use 1e-12 absolute plus 1e-12 relative tolerance
for continuous values. To roll back, restore the prior adapter solver and
electrical decoding helpers, rebuild and restart all workers together.

#### Power loop measurements

On Apple silicon with Rust 1.100.0, 40 captured ABI 11 calls across the
four entry points returned identical deterministic term bytes. The
reference studies also matched the scalar caller and both loopback peers.
Eight alternating pairs in one VM used one imaging asset and 12 requests.
Times below are medians with ranges in milliseconds. The battery stage
includes the dirty call and conversion. Whole reports matched in every pair.

| Generation | Battery before | Battery after | Whole before | Whole after |
| --- | --- | --- | --- | --- |
| Rated | 12.41 (12.30–12.76) | 12.23 (12.01–12.61) | 1302 (1299–1330) | 1304 (1299–1322) |
| Fixed voltage | 15.78 (15.57–17.11) | 15.99 (15.82–16.39) | 1308 (1305–1358) | 1312 (1307–1332) |
| Fixed voltage with structure | 154.99 (154.51–159.01) | 150.77 (149.97–154.78) | 2038 (2026–2043) | 2033 (2023–2048) |

The first implementation copied a wire summary through each proposal.
Its rated battery stage rose from 12.29 to 14.57 ms. Observing accepted
steps in place and inlining storage wrappers removed that repeatable
penalty. The shorter rated NIF probe still varied from 27–33 to 27–38 µs
per call, medians 29.3 and 30.5 µs. Invalid spans used to isolate decoding
and setup gave medians of 2.6–4.5 µs before and 2.6–5.0 µs after across
six configurations. These probes include scheduling and return overhead.
Whole-planner ranges overlap.

In eleven rotating release trials of 64 one-second rows, direct point
evaluation plus storage, proposal/commit and iterator replay respectively
took 77/79/92 ns per rated energy step and 208/214/224 ns per rated
circuit step at the median. The direct baseline used prepared midpoint
epochs. Replay additionally checks adjacency and midpoint resolution.
Partly shaded tracking took 6.65–6.74 µs per interval across the six
medians. No measured variant allocated after warming array scratch.
The counts exclude setup, inputs and retained observer history.

### Array articulation

[Attitude](../crates/orbital_attitude_articulation/src/lib.rs) predicts a
sampled drive under held midpoint commands. Use `Drive::new` with a unit
zero-angle normal and zero, one or two axes ordered from the bus outward.
Supply reachable angles in degrees and rates in degrees per second. Use
unit axes, with the inner axis perpendicular to the outer axis and the normal.
`Mode::Track` adds each optional offset to the selected winding.
`Mode::Commanded` takes absolute angles, with a missing angle requesting
braking to rest. A singular tracking direction brakes the outer joint.
The 0.01 cosine rewind band favors shorter travel near a stop.

`Axis::execute` predicts a move from the incoming rate. `Drive::advance`
returns the proposed drive and midpoint incidence. The caller commits
the proposal. These kinematics use degree axis rotations and finite travel.
The prescribed reaction-wheel hold remains a separate resource model.

### Articulated replay

The [standalone application](../examples/articulated_array_consumer/README.md)
calls [Model::replay](../crates/orbital_mission_analysis_articulated/src/lib.rs)
with a covered UTC trajectory, a mesh, rated generation, held loads, a store
and up to 32 panels. Use inertial mounts for a stationary hold or supply a
single prescribed phase for body mounts. Observe bus watts and the battery
step only after acceptance. A midpoint, solar or storage stop leaves the
failed interval uncharged. Resume with the returned panels and battery,
adding the accepted count to the original skip on the same mesh.

For a stationary initial pass, supply a Sun cone that bounds every remaining
ray. A declined probe continues exact replay. An enclosure bounds joint
positions, braking points and midpoint cosines. It returns the state at
entry, with the tail still unevaluated. To audit, resume with the returned
proofs and no cone. A failed panel check stops before battery acceptance.

[NativeBattery](../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/native_battery.ex)
selects ABI 11 for eligible energy stores. Elixir retains configuration,
terminal energy certification, budgets, scalar recovery and publication.
With the [optional build](#orbit-generation) loaded, include
`test/orbital/mission_reference/articulated_replay_test.exs` in the same
integration command to exercise two workers and retry. To roll back,
restore the former arrays adapter, manifests, locks and selection entries
together, rebuild and restart all workers. The scalar path runs without
the optional library.

### Regulated battery replay

The [consumer](../examples/battery_consumer/src/main.rs) runs by path with
`tools/check_rust_consumers` and by local pinned revision with
`tools/check_rust_consumers --git`. Neither library needs a registry or BEAM.
Choose one storage model and split the timeline at every load, generation or
temperature change. Supply contiguous half-open [start, end) spans in seconds
from one declared epoch. Use separate generation, mode load and phase load in W.
The net is (generation − mode) − phase. Positive net charges the pack.

- For ideal or rate-limited storage construct a `Store` and `State`. Call
  `Store::step` or `replay` with caller-owned output. Rate clips apply to bus
  watts before efficiency. The battery gains surplus × charge efficiency or
  loses deficit / discharge efficiency. State energy and reserve use battery
  Wh. Unserved demand and curtailed generation accumulate on the bus in Wh.
  Equality satisfies reserve. The first violating index and offset in seconds
  are in `Progress.violations`. Add the offset to that interval's start once.
  A failed replay carries the completed count and state. Missing power is
  distinct from invalid input. The separate lumped trace accepts signed Wh
  without conversion and its owner is outside mission analysis dependencies.
- For converter-coupled packs validate `Cell` once with `Pack::new`. Supply
  fractional SOC knots, temperature rows in K, open-circuit V, entropy V/K,
  ohms, F, effective cell capacity in coulombs (Ah × 3600), series/parallel
  counts and directional limits. Pass explicit `State` and intervals to
  `Pack::step` or `replay`. Use the starting cell temperature including any
  prior thermal update. Positive pack A discharges. State carries fractional
  SOC, cell polarization V, absolute pack Ah, signed pack heat J and bus Wh
  residuals. For explicit thermal coupling include heater W in the load and
  return interval heat J divided by positive duration to the network.
  Reserve uses the lesser endpoint SOC. Discharge capability records the
  first limited piece and reason. Read `History.violations.reserve`, `supply`,
  `capability` and `temperature` separately for each first failing interval
  and offset. Capability includes the limiting mode. Reserve uses the first
  failing endpoint, temperature the interval start, and supply the first
  limited piece. A capability failure confined to the endpoint uses that
  endpoint and its mode. Read the corresponding margin from `steps[index]`.
  Both replays return `Err(Failure { error, progress })` for missing data,
  invalid input or solver failure. The rejected row is at `progress.completed`
  for energy and `progress.steps.len()` for circuit. Only the completed prefix
  has advanced state.

Physical violations advance both models. Restart from the last completed state
at the same boundary. A different grid may change circuit integration error.
The [model guide](../packages/orbital_mission_analysis/docs/mission_planning/battery_equivalent_circuit.md)
gives the heat and taper conventions. The [ground batch](../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/battery/batch.ex)
uses private ABI `resource_v1` with ordered duration and three power terms per
row, explicit state and one model per chunk. Battery and thermal share
`Precompute.reduce` for ordered consumption, scalar suffixes and early stops.
The battery binding prepares numeric rows across segment boundaries within
the local budget. Thermal uses `Model.precompute/5` for callback functions
within one segment under its own eligibility checks. Scalar callbacks remain available
for mixed or unresolved inputs. The optional platform adapter retains ABI 11,
including its supported-prefix stop on an infeasible predictor. [Direct bus replay](#direct-bus-replay)
uses the shared RC and taper methods.

Run `tools/test --jobs 1 --only-changed orbital_mission_analysis -- --include integration test/battery_workers_test.exs test/orbital/mission_analysis/resource/battery_batch_test.exs`.
These checks compare exact same-build terms, hand balances and two loopback VMs
including a lost result and explicit retry. Across math profiles use absolute
plus relative tolerance of 1e−12 each for continuous values and exact decisions.
To roll back declared dispatch use the scalar reduction for all chunks.
Revert the optional platform extraction separately and rebuild each worker
before switching numerical builds.

#### Declared power measurements

One fixed-attitude asset used 1,440 one-minute intervals with alternating
45-minute blocks of 2 W and 0 W generation and a 1 W load. The energy
store used the consumer's 100 Wh example. The circuit used its 1 Ah cell
at 298 K with a 30 s RC time constant. Each row gives medians over 21
alternating runs in fresh BEAM processes on one 8-core arm64 host with
Rust 1.100, Elixir 1.20 and OTP 29. Whole `Runner.sampled` times include
grid creation, a constant state callback, orientation, conversion and reporting.
Reports and evaluation counts matched the scalar baseline exactly.

| Case | Scalar → batch ms | Reductions, thousands | Process KiB on return | Process KiB after GC |
| --- | ---: | ---: | ---: | ---: |
| Compact energy | 6.101 → 5.303 | 967 → 767 | 62 → 160 | 34 → 34 |
| Compact circuit | 13.239 → 7.603 | 1,304 → 901 | 160 → 258 | 54 → 54 |
| Full energy | 9.238 → 8.070 | 1,135 → 930 | 1,768 → 1,765 | 1,537 → 1,537 |
| Full circuit | 16.757 → 10.803 | 1,473 → 1,065 | 2,502 → 4,614 | 2,487 → 2,487 |

These are process snapshots with the result live, excluding native allocations
and peak RSS. No referenced off-heap binaries were observed. Temporary heap
growth is largest for full circuit evidence. Chunks hold at most 64 intervals.
At 16 intervals compact energy took 71 → 60 µs and circuit 146 → 91 µs.
Four-interval runs stay scalar. Work and admission allowances cap lookahead
alongside the remaining resource evaluations. The runner charges each row
in order, including fleet workers. Short tails and unresolved forcing use
scalar evaluation. The [public planning test](../packages/orbital_mission_analysis/test/orbital/mission_analysis/resource/runner_test.exs)
checks declared dispatch against the scalar provider through `MissionAnalysis.run`.

In isolated 64-row constant-generation probes, input and charge took about
0.24 µs per interval for either model. Preparing and calling the binding
took 0.34 µs for energy and 0.61 µs for circuit, with another 0.07 and
0.09 µs for result projection. Separately, release Rust replay of the day
took 16 and 156 ns per row respectively (median of eleven 100-replay loops).
Energy used 112 bytes per output row in caller storage and circuit allocated
176 bytes per row on this build. These microbenchmarks use different forcing
and allocation patterns and do not sum to the whole-caller times.

Repeating the compact day with a 7,000 km radius orbit, 60 s trajectory
anchors, midpoint state sampling and a sampled rotating attitude profile
gave 11.521 → 10.451 ms for energy and 18.015 → 12.184 ms for circuit.
The reports matched exactly. Timing input and budget charging separately
over 1,440 midpoints gave 5.512 and 5.422 ms, about 53% and 45% of the
respective batch times. These shares warrant investigating reuse of prepared
inputs. Skipping callbacks needs a separate decision because missing state
or orientation can change coverage even with declared watts.

### Fixed propulsion

The [portable library](../crates/orbital_propulsion_system/src/lib.rs)
ports thrust combination and tank allocation from Elixir. It reuses
Foundation's `Vector3`. Pass a correctly rounded square root to
`Unit::checked`, `combine` and `OperatingPoint::checked`. Units are N, s,
kg/s and a dimensionless body axis. Select enabled units in firing order.
The resultant must exceed 1e-12 of scalar thrust before efficiency.
Normalization multiplies by the reciprocal norm. Each jet contributes
positive flow F/(9.80665 Isp) even when efficiency reduces delivered thrust.

`Tank::load` accepts kg and fractions of rated capacity, writes one mass
per reserve and returns a balance and optional free volume. Supply a
matching output slice and discard it on failure. A host budget can start
`Balance::checked(floor_kg, usable_kg)` directly from the ground system.
Size each demand against `mass_kg()` before calling `charge`. Stop at the
first exhaustion. A shortfall above 2e-14 times the larger of demand and
available mass refuses the entire charge. Smaller shortfalls are reported
and the charge is capped at available mass. The [host budget](#maneuver-budget-replay)
sizes and charges ordered demands. Deployment uses the ground gravity
constant for its separate exponential and logarithmic calculations.

The [ground adapter](../packages/orbital_propulsion/lib/orbital/propulsion/native.ex)
batches a selected mode prefix and separately batches all reserve rows.
Inputs above 4096 bytes run on dirty CPU schedulers. The normal limit
includes headers, selected units and reserve records. See the
[package guide](../packages/orbital_propulsion/README.md#numerical-contract)
for binary64 limits and the independent ground checks.

Run `cargo test -p orbital_propulsion_system --locked --offline` and
`tools/check_rust_consumers`. The [standalone application](../examples/propulsion_consumer/src/main.rs)
checks closed-form cant losses, a subset, cancellation and an ordered
refusal. The [ground tests](../packages/orbital_propulsion/test/propulsion_test.exs)
freeze pre-port words and digests. With `--include integration`, two
loopback workers swap placements and a survivor recomputes an unpublished
job after loss. There is no checkpoint or automatic retry. The
[budget test](../packages/orbital_maneuver_design/test/budget_test.exs)
checks separately propagated mass loss within 1e-9 kg and the flow
equation within 1e-12 kg. Revert the adapter switch to restore the
Elixir arithmetic at the selection boundary before removing the crate
and its registrations.

### Ordered resource projection

The [standalone example](../examples/resource_projection_consumer/src/main.rs)
uses `orbital_resources_projection` with a single portable recorder dependency.
Pass `Initial` to `Projection::new` and call `advance` in chronological order.
A rejected change leaves the previous state intact. Inputs are finite binary64
decimal MB and Wh, nonnegative except for the signed battery delta. The
ground call already normalizes quantities to floats. It preserves original
metadata and typed totals, including integer zeros for empty sums.

The [binding](../packages/orbital_resources/native/resources/src/projection.rs)
receives one nonempty matched history at a time. Each native-endian row
has three doubles (production, offer, consumption minus generation) and
returns thirteen doubles. Optional nonnegative results use −1 for absence.
OTP supplies before-values from the preceding result. The normal entry
accepts at most 256 rows. Longer histories use dirty CPU. Empty histories,
stored reports, validation, sorting, policy, summary fallbacks, approval
and evidence stay in OTP. There is no scalar retry on binding or arithmetic
failure. An overflowing floating-point operation raises `ArithmeticError`.
On failure after a completed prefix, the binding returns that prefix and
the failed index internally. OTP checks earlier evidence before raising.
A malformed nested capacity model can still raise `FunctionClauseError`
even on an observation. No partial report is published.

A bounded recorder starts each activity at the lesser of fill and capacity
and round-trips through bits. Initial excess counts once in cumulative loss.
Without capacity, delivery is limited by known fill plus production. Without
fill, the planned amount is counted and fill remains unknown. Cumulative
demand always counts offers. Battery use floors at zero after each change
and may exceed capacity. Zero capacities still expose violations but yield
no fraction. Ignored activities apply zero changes in their original slots.

The [shared service cases](../packages/orbital_resources/test/fixtures/projection.txt)
start at 95 of 100 MB. A 10 MB observation loses 5 MB without prior service.
An allocated 30 MB downlink or one with no allocation status leaves 25 MB free
after collection. Tentative allocation or missing throughput gives no relief.
Even a planned transfer with reported actual volume zero can improve this
projection. A shadow decision requires independent confirmed samples, such
as 65 MB used after confirmed service and separately measured battery energy.
Neither projected value is a measurement.

Run `cargo test --locked --offline -p orbital_resources_projection` and
`tools/check_rust_consumers`. The [baseline](../packages/orbital_resources/test/projection_baseline_test.exs)
checks exact deterministic terms and canonical JSON against the scalar
reports. Run the [two-worker checks](../packages/orbital_resources/test/projection_workers_test.exs)
with `tools/test --jobs 1 --only-changed orbital_resources -- --include integration test/projection_workers_test.exs`.
Revert the projection switch, library, binding functions, consumer, locks
and registrations together to restore the scalar implementation. Keep the
shared energy binding, rebuild and restart matching workers. Artifacts
need no conversion.

Thirteen alternating warm pairs in fresh BEAM processes compared the original
scalar module to the complete change on arm64 macOS (OTP 29, Rust 1.100).
The input alternated two 2.1 MB observations with one 5.5 MB offer and
distributed activities round-robin. Ratios are new time divided by old time.
The comparison includes preparing effects once and reusing evidence in OTP.

| Call | Summaries × activities each | Median µs before / after | Ratio p10 / median / p90 |
| --- | --- | --- | --- |
| report | 1 × 1 | 51.3 / 46.2 | 0.880 / 0.918 / 0.948 |
| report | 1 × 128 | 4,099 / 3,452 | 0.837 / 0.842 / 0.863 |
| report | 1 × 1,024 | 32,907 / 27,242 | 0.826 / 0.832 / 0.836 |
| flow_report | 1 × 1,024 | 45,199 / 39,431 | 0.864 / 0.870 / 0.882 |
| roll_forward | 1 × 1,024 | 45,046 / 39,574 | 0.871 / 0.880 / 0.885 |
| report without storage capacity | 1 × 1,024 | 32,225 / 26,935 | 0.826 / 0.835 / 0.839 |
| report | 8 × 128 | 34,077 / 28,473 | 0.822 / 0.836 / 0.844 |
| report | 64 × 1 | 3,587 / 3,271 | 0.892 / 0.909 / 0.937 |

Most of the gain comes from reusing prepared effects and evidence in OTP.
Against the intermediate scalar refactor, median report ratios were 1.036,
1.023 and 1.026 for one activity, 1,024 activities and 64 single-activity
histories. That version skipped some evidence checks. Restoring them and
switching arithmetic increased one-row flow_report time by 5.8% against
that intermediate version. With identical final OTP checks and only the
arithmetic changed, the corresponding report ratios were 1.023, 0.992
and 1.008. The native batch alone cost about 1 µs more for a single row
and had little effect on total time at scale. The matched one-row
flow_report ratio was 0.963.

For one history of 1,024 activities, median sampled process peaks changed
from 3.15 to 3.15 MB for report, 5.09 to 4.20 MB for flow_report and
5.09 to 5.09 MB for roll_forward. With eight histories of 128 rows, the
report peak rose from 3.15 to 5.09 MB. Sampling every millisecond can miss
allocations and excludes native and off-heap buffers. Input and output
binaries together cost 128 bytes per row. At 256 rows median packing,
native and unpacking times were 9.61, 5.41 and 47.09 µs. The normal call
stayed below 6 µs at p90. At 257 rows the dirty call took 9.67 µs median.
The release kernel alone measured 19.4 ns per change.

### Lumped battery energy

The [resources adapter](../packages/orbital_resources/native/resources/src/lib.rs)
takes one binary64 Wh delta per admitted activity, including zero for ignored
rows. It returns unconstrained energy, depletion, overflow, bounded energy
and charge fraction (40 bytes per row). The normal entry rejects more than
256 rows. Larger batches use dirty CPU. The public trace limits are unchanged.
The portable library adds the delta before computing residuals, keeps the
first operand on signed zero ties and clamps low then high. A sub-ULP change
can disappear at full charge. This differs from recorder headroom arithmetic.
The initial charge division, link and status policy and trace evidence stay in OTP.

The [shared cases](../packages/orbital_resources/test/fixtures/energy.txt)
select Cargo and Resources. The release Thumb probe links without allocation
or a reachable panic, and the host counter measured no allocations for 16,384
steps. Run the recorder worker checks below with `test/energy_test.exs` too.
Complete pre-switch fixtures include charge initialization and combined losses.

On the recorder workload below with the recorder batch already enabled,
13 alternating warm pairs in fresh processes gave the following whole-trace
results (same runtime and host profile). Ratios are paired after/before.

| Rows | Median µs before / after | Ratio p10 / median / p90 |
| --- | --- | --- |
| 1 | 100.23 / 100.32 | 0.962 / 1.016 / 1.052 |
| 128 | 4989 / 4932 | 0.969 / 0.993 / 1.007 |
| 160 | 6109 / 6182 | 0.987 / 1.001 / 1.021 |
| 2 × 128 | 9755 / 9828 | 0.996 / 1.008 / 1.023 |
| 32 × 128 | 167945 / 169444 | 0.987 / 1.010 / 1.026 |

Median changes were within 5%. At 160 rows the median sampled process
peak was 689,408 → 689,400 bytes and referenced off-heap binaries were
153,107 → 153,107 bytes, sampled at 1 ms. The earlier recorder increase
is already present before adding energy. The extra 7,680 bytes of energy
input and output are short-lived and sampling can miss them. Process size
includes heap capacity and excludes native memory. No speedup is established.
A separate GC trace saw both allocation sizes with the same data model.
A 35,462-word heap explains the 0.271 MiB observation and 86,071 words
explain 0.657 MiB. Tracing changed collection timing and even reversed
which row count took the larger heap. These are heap growth steps, not
an estimate of retained bytes per row.
To roll back energy, revert the trace caller, energy functions, member,
locks, example and registrations together. Keep the shared compiler and
projection binding. Restart workers on a matching build.
No trace conversion is required.

Clean/warm Mix builds changed from 14.43/0.60 to 19.35/0.66 seconds for
Resources. A clean Campaign build changed from 49.39 to 54.90 seconds,
with a 1.27 second warm rebuild after the switch. The original warm run
overlapped the source change and recompiled Resources, so it is excluded.

### Shared site demand

[Mission Analysis scheduling](../crates/orbital_mission_analysis_scheduling/src/lib.rs)
uses fixed half-open windows in seconds. An assigned credit overrides endpoint
subtraction for captures. Each visit earns at most the site's remaining demand
times its priority. Resources have independent units and balances per asset.
The [external schedule](../examples/shared_demand_consumer/README.md) checks a
contested case by enumeration and replays a capacity trim.

- Through twelve eligible windows, `joint` searches all feasible subsets. Equal
  scores prefer the smallest sorted list of byte IDs. With balances, positive
  credit, priority and affordability are required. Without balances even a
  zero-credit window can improve the tie. The host returns chronological
  bookings. Ground callbacks retain their reverse joint order.
- Larger plans commit proposals in asset ID order. The ground coordinator can
  run groups touching disjoint sites in the same wave. Each asset ignores
  exhausted or zero-priority sites. At a common ending window, labels with
  identical limited-site usage retain the better score and break ties locally.
  A limited site has multiple visits whose combined duration exceeds its cap.
  Exactness applies to this recurrence before capacity trimming. It gives
  neither a globally optimal fleet nor a global tie guarantee.
- More than 128 filtered rows, more than eight limited sites or a new 257th
  usage key at one endpoint restarts selection with the sweep. Updating a
  key at capacity is allowed. Same-site releases precede changed-site releases,
  then starts at equal times. The sweep retains four alternatives per frontier
  in stable score order, deduplicating by score representation and last ID.
  The first best score wins. No approximation bound is assumed.
- For captures, the prepass counts distinct later eligible providers. Trim
  by descending weighted duration, fewer later providers, then ID. Fit again
  chronologically because fractional budget subtraction is order sensitive.

Integer products and sums preserve integral precision. Floating operations
use binary64 in source order. The binding probes the VM for large integer
conversion. Standalone callers default to nearest rounding and can choose
`Conversion::Limbs64` to match word-wise conversion. Numerical comparisons
use value while history keys preserve number type and floating bits.

The [binding](../packages/orbital_mission_analysis/native/scheduling/src/lib.rs)
runs eligibility and search on dirty CPU schedulers. An asset with no remaining
demand skips packing. Accepted service uses a regular scheduler through 32
fixed-size debits, with both lists bounded before decoding, then dirty CPU.
OTP keeps validation, partitions, reserve callbacks, evaluation
and report generation. Selection uses provisional debits. Feedback checks
accepted opportunity, request and asset identities against the current group
before debiting actual durations in evaluator order. The host's consuming
`Proposal::commit` checks the demand snapshot and rejects duplicate or unknown
indices. Neither path provides durable exactly-once execution. Retry a lost
call from the saved input and publish the successful result once.

[Scalar replay](../packages/orbital_mission_analysis/test/support/shared_demand_scalar.ex)
remains test-only. To roll back, revert the caller switches together, restore
the scalar module to the scheduling layer, rebuild and restart matched nodes.
Repeat the frozen schedules and peer checks before resuming publication.

In a bounded trial on an eight-core Apple host, 15 alternating pairs after
three warm-ups compared the original facade and the native caller in fresh
tasks. Each pair checked the full output. Median times include conversion.

| Case | Scalar µs | Native µs | Paired ratio, p10 / median / p90 |
| --- | ---: | ---: | --- |
| Joint, 12 windows | 1276.5 | 160.0 | 0.119 / 0.124 / 0.143 |
| Exact, 128 windows | 2861.4 | 1368.4 | 0.470 / 0.476 / 0.483 |
| Sweep, 129 windows | 770.6 | 303.0 | 0.369 / 0.394 / 0.403 |
| Capture, 64 windows | 729.8 | 498.5 | 0.647 / 0.683 / 0.714 |
| Partition selection, 64 assets × 16 | 6606 | 5601 | 0.803 / 0.853 / 0.909 |
| Feedback fold, same inputs | 8206 | 8056 | 0.909 / 0.997 / 1.080 |
| Public run, 32 assets × 2 requests | 1976 | 2006 | 0.949 / 1.016 / 1.048 |

The public case used five calls per sample. Peak process RSS across the
combined trial was 156.4 MB. Median post-fold task memory was 690 kB scalar
and 427 kB native, excluding native allocations. A separate instrumented
build measured time outside the Rust solver, including packing, dispatch
and return conversion. Median shares were 68% at two rows, 10% at twelve,
5% at 128 and 35% at 129. The public result supports no speedup claim.
In a deliberately contested case the sweep scored five against a feasible
nine after equivalent red visits crowded blue out of the frontier.

### Mission recorder timeline

The [host library](../crates/orbital_mission_analysis_timeline/src/lib.rs) owns a
dynamic history and uses the portable recorder for simultaneous admission.
The [external example](../examples/timeline_consumer/src/main.rs) uses elapsed
TAI seconds from J2000. Use the same epoch and scale for every component,
including the original mission contact epochs. Split the common mesh at phase,
load, illumination, heater, generation and allocated contact changes. Other
components supply watts over each interval, signed Wh changes, energies in
joules, temperatures in kelvin and fractional state of charge. The recorder
takes only post-compression bits and net bit/s. It does not infer electrical
load from traffic.

1. Construct `Limits` with usable capacity, headroom reserve and independent
   write/read limits. Supply `State { stored, ..State::default() }` in bits.
   Individual rates and capacity are bounded by 10¹⁵, epochs by ±10¹² s.
2. Pass contiguous `Span` values in time order, including explicit idle spans.
   Generation adds mode and phase rates. Use `Some(0.)` for known zero and
   `None` for unknown generation, transmitter cap or delivery. Supply sorted,
   nonoverlapping `Contact` values with assigned rate times efficiency.
   All intervals are half-open. An optional initial zero-duration observation
   checks the mode and contact at its start without moving bits.
3. Call `replay(limits, initial, &spans, &contacts)`. The linear sweep keeps
   every input edge and splits at contact changes. Rows retain input and
   contact indices. Unknown stops before the affected span, returning its
   index, epoch and the prefix state. Invalid limits, state, contact, span or
   arithmetic return an error without publishing a partial history.
4. Inspect signed margins and actual volumes. A positive requirement reserves
   the entire read port. The displaced offer counts as preempted and unused.
   Ordinary unused service measures empty playback after rate caps. A negative
   margin records a violation and the history continues. Within the first
   failing row the earliest estimated crossing wins, with ties in read,
   delivery, reserve, capacity, write order. Rate checks apply at the start.
   The existing ground report retains the interval and midpoint evidence.
   Resume at the next identical grid edge with the returned state and the
   same contacts. Keep the prefix's first issue. Changing the grid may change
   rounding and the first failing interval. Compare exact terms on the same
   build and mesh. The nonlimiting subdivision test allows 10⁻¹² bit.

**Hand check.** Start at 8 of 20 bits, write limit 6 and read limit 4 bit/s.
The adjacent allocations [2.5, 5) and [5, 20) each offer 8 bit/s, with a
4 bit/s transmitter cap. Generation at 4 bit/s until 2.5 s brings fill to 18.
At 2 bit/s until 5 s, 5 arrive and 10 leave, leaving 13. Mandatory delivery
at 4 bit/s takes over until 11 s. Generation continues at 2 until 9 s, so
16 leave and 5 remain. Generation stops and the last 5 leave by 10.25 s.
The 3-bit shortfall is distinct from 48 preempted bits. Empty ordinary
playback continues to 20 s. Five seconds at 4 bit/s then fill the recorder.
The FIFO example submits only the active service, using a synthetic offer
for required playback. Initial 8 plus 43 written equals 20 stored plus 31
served. The ledger separately attributes lots and delays.

The [runner](../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/runner.ex)
retains its mesh and consumes compact and full evidence in order. The
[Mix-built binding](../packages/orbital_mission_analysis/native/timeline/src/lib.rs)
accepts 8–128 prepared rows per ground batch and up to 512 contacts.
Above 128 contacts the wrapper selects dirty CPU. Each returned row occupies
184 bytes. Only pure numerical work runs ahead. Per-sample provider calls,
budget charges, evidence and early stops stay in OTP. The initial sample,
compact contact-free repeat optimization, short levels and tails, unknown
or invalid modes, unavailable library and mismatched partitions use scalar
steps. The idle certificate and acquisition policy remain external.
The independent plan verifier is unchanged.

Run `tools/test --jobs 1 --only-changed orbital_mission_analysis -- --include integration test/timeline_test.exs test/timeline_workers_test.exs`
for the [frozen reports](../packages/orbital_mission_analysis/test/fixtures/timeline.json),
seeded digests, provider failures, reverse-order loopback replay, retry and a
worker without the binding. Run the mission reference attitude task tests for
the saved FIFO budget. These checks do not measure physical network cost.
Use `tools/check_rust_consumers` and `tools/check_rust_consumers --git` for
the independent path and revision builds. For rollback, restore scalar
reduction in the runner and redeploy matching builds to all workers.
Keep checkpoint compatibility checks and rerun the frozen cases.

With Rust 1.100.0 on arm64, 13 release trials of 1,000 histories of 4,096
one-second spans took a median 36.47 ns per interval (36.23–36.95).
Each history had one aligned contact and mandatory service every eighth
span. A counting allocator recorded one allocation and 1,081,344 peak live
bytes per replay above caller inputs. Inserting new edges can grow the vector.

On arm64, OTP 29.0.5 and Elixir 1.20.4, an isolated 8,640-step scalar
loop with required playback took 9.58 ms versus 42.2 ms for the sampled
level. The trivial state callback and fixed orientation alone took 1.58 ms.
These separate loops estimate the share available to optimize. The first
batch implementation still validated every fixed-layout result as a custom
callback and took 34.44 vs 34.02 ms for the compact day. The runner now
uses the checked columns directly and retains callback validation for scalar
and custom models.

The following are 13 alternating warm pairs in fresh BEAM processes using
the original and switched modules. Times include grid construction, provider
calls, packing, decoding and report construction in `Runner.sampled/8`, before
JSON projection. The day has 24 hourly phases, 24 assigned contacts, required
delivery every fourth hour and a 10 s grid. Idle has a single contact-free
hold. The tiny case repeats a 50 s level 300 times per trial.

| Case | Median ms scalar → batch | Slowest ms | Median recorder stage ms | Sampled process peak bytes | Referenced binary bytes |
| --- | --- | --- | --- | --- | --- |
| Compact day | 33.816 → 28.693 | 38.739 → 32.143 | 32.747 → 27.596 | 201512 → 197824 | 0 → 283200 |
| Full day | 43.551 → 39.243 | 45.567 → 39.988 | 40.203 → 35.861 | 11237832 → 13103520 | 0 → 336448 |
| Idle, scalar | 7.314 → 7.082 | 7.580 → 7.401 | 6.125 → 5.885 | 43064 → 68552 | 0 → 0 |
| Tiny, scalar | 0.0394 → 0.0387 | 0.0403 → 0.0402 | 0.0365 → 0.0356 | 68848 → 112088 | 0 → 0 |

Process and off-heap binary peaks are medians of 1 ms samples. They can miss
short allocations, include garbage awaiting collection and exclude Rust
scratch space. Full evidence used more memory. Both day runs dispatched
8,640 rows. The first cold compact batch took 245 ms versus 43 ms scalar,
including first module and library load. Small timing differences on scalar
paths are inconclusive. These local measurements do not establish fleet
throughput or whole-worker memory limits.

### FIFO budgets

The [ledger adapter](../packages/orbital_data_storage/native/recorder/src/ledger.rs)
accepts a whole sorted fleet on a dirty CPU scheduler. No native threads are
started. OTP validates assets, interns identifiers, supplies the active order
and restores contact evidence. A later validation failure first checks earlier
assets for a reduction error. OTP retains coverage, closure and canonical
identity. The host reducer shares the portable recorder's checked balance
and split operations and keeps dynamic lots and delay ranges off the BEAM.
It integrates the piecewise linear delay CDF in reverse delivery order,
with point masses at exact knots and reverse asset order across a fleet.

Integer inputs and integral intermediate results in the reducer must fit
signed 128 bits. Wider counts formerly accepted as arbitrary precision
raise `ArgumentError`. If a capacity correction exhausts the queue, the
reducer now raises `ArgumentError` with "FIFO capacity differs from recorder"
where the previous tail match raised `MatchError`. Division and mixed operations use binary64.
`Number::Integer` rounds directly. `Number::Limbs64` rounds the magnitude
one 64-bit limb at a time, as observed on OTP 29.0.5. The adapter probes
the worker at a halfway case plus one and rejects unknown results. Mixed
comparisons preserve integer precision. Min and max keep the first tie.
Instant volumes use an integral unit duration, independent of bandwidth.
Time edges use floating seconds while the horizon and raw source end
retain their input types.

Ground source and contact indices follow the runtime's map traversal.
Active rows use increasing indices through 32 keys. Above that threshold
the caller passes ranks from a full index map. On the pinned runtime
50,000 grow/shrink steps matched the induced subset order. This is a
runtime assumption, not a portable ordering guarantee. Recheck it before
changing runtime and use matching worker builds.

Run `tools/test --jobs 1 --only-changed orbital_data_storage -- --include integration`.
The frozen scalar reference checks canonical bytes for 240 seeded mixed
assets, wide counts and a large active set. The packet oracle and hand
queue check conservation and delay independently. Two local loopback
peers replay the complete campaign and illumination fixtures in reverse
submission order, restore input ordering and retry a corrected overlap.
A peer without the binding cannot produce a report. This exercises local
placement only. No scheduling, persistence or retry policy changes.

On the same arm64 host with OTP 29.0.5, Elixir 1.20.4 and Rust 1.100.0,
11 alternating warm pairs in fresh processes compared the frozen reducer
and the native caller including conversion. Whole budgets include identity.
Synthetic inputs alternate one second producing 12.5 bits and one offering
15 bits at a 14 bit/s cap, with 10 bits of storage and 50 rotating sources.
All outputs matched. Peak BEAM process bytes are medians sampled at 1 ms
during whole calls, excluding native and off-heap memory.

| Workload | Reduce µs before / after | Budget µs before / after | Paired budget ratio p10 / median / p90 | Process bytes before / after |
| --- | --- | --- | --- | --- |
| Campaign, no events | 2.40 / 7.54 | 11.06 / 14.11 | 1.164 / 1.299 / 1.342 | 42,224 / 34,560 |
| Illumination, 30 rows | 94.05 / 49.83 | 170.38 / 121.68 | 0.704 / 0.723 / 0.732 | 150,744 / 372,456 |
| 100 rows | 391 / 227 | 720 / 561 | 0.771 / 0.781 / 0.791 | 1,130,912 / 973,376 |
| 1,000 rows | 3361 / 1872 | 5311 / 4319 | 0.780 / 0.815 / 0.833 | 1,175,064 / 3,147,352 |
| 10,000 rows | 34733 / 18345 | 60318 / 39787 | 0.644 / 0.660 / 0.692 | 23,247,720 / 23,247,832 |
| 8 × 1,000 rows | 27289 / 15003 | 48508 / 33376 | 0.658 / 0.680 / 0.730 | 17,938,440 / 20,484,056 |

The empty campaign budget cost 3.05 µs more, within the 5 µs allowance.
The dirty scheduler keeps unbounded input decoding and dynamic replay off
normal schedulers. Other batches were faster, sometimes at higher process
memory. The illumination and 1,000-row increases may reflect the decoded
fleet result coexisting with prepared inputs and contact maps. The samples
do not isolate the cause and can miss short peaks. The 10,000-row budget also referenced
1,597,111 bytes of off-heap binaries at the median sampled peak in both runs.
A separate standalone counting allocator measured 5,825,728 peak live bytes
for the 10,000-row Rust replay including 1,440,256 bytes of input. This
excludes adapter conversion, the optional order table and BEAM memory.

In 13 release trials of 1,000 × 4,096 recorder steps, the shared formulas
measured 6.58 ns per interval and 9.96 ns per atomic change after inlining
`balance`. A first run measured 12.47 and 14.96 ns, above the earlier
interval target. Separate matched compiler controls gave 12.63 / 14.99 ns
for the original and 12.40 / 14.97 ns for generic arithmetic before inlining.

To roll back, restore the Elixir reducer and latency module with their
callers, recorder formulas, binding and lock. Revert the host member,
registrations, examples, checks and documentation together. Rebuild
and restart matching workers. The checked artifacts need no migration.

### Portable recorder

[ResourceStateTrace](../packages/orbital_resources/lib/orbital/resources/resource_state_trace.ex)
prepares status and link-limited effects and calls
[the recorder adapter](../packages/orbital_data_storage/native/recorder/src/lib.rs)
once per nonempty history. It packs pairs of binary64 bit volumes and returns
fill, delivery, overflow and unmet service in decimal MB. The portable step
converts fill back to bits for each change, even with zero traffic. Bandwidth
rejection precedes capacity loss. Headroom is computed before addition to
detect sub-ULP overflow. Basic operations use the scalar Elixir order, with
first-argument ties for signed zero. The matched build requires exact results.
A seeded check exercises one million full-capacity MB round trips across
integer, decimal and widely varying binary exponents. If a round trip ever
exceeds capacity, the binding raises `ArgumentError` without clamping.

The [shared table](../packages/orbital_data_storage/test/fixtures/recorder.txt)
checks signed bits and saturation splits. The [trace fixtures](../packages/orbital_resources/test/fixtures/recorder_traces.json)
freeze complete pre-switch artifacts including source evidence, ordering,
invalid and ignored rows, an integer link cap and the sub-ULP case.
Two independent local BEAM peers replay each case in reverse submission
order and assemble by index. A bad initial capacity fails and the corrected
case runs on the other peer. A peer missing the library fails to load it and
cannot return a nonempty trace. This exercises local worker compatibility,
without adding a scheduler or changing checkpoint or retry policy.

```sh
tools/test --jobs 1 --only-changed orbital_resources -- --include integration test/recorder_trace_test.exs test/recorder_workers_test.exs
cargo test -p orbital_data_storage_recorder --locked --offline
packages/orbital_data_storage/dev/check_recorder_target
```

The single-test counting allocator recorded zero allocations over 16,384
intervals and atomic updates with caller storage. The release Thumb probe
links the stepper, splits and atomic update with runtime arguments, no allocator
and an unresolved symbol on panic. Replacing the probe's `unwrap_or(-1.)`
with `unwrap()` in a temporary copy failed the link on `reachable_panic` as
expected. This establishes linkability only.

On an eight-core arm64 host (OTP 29.0.5, Elixir 1.20.4, Rust 1.100.0),
13 warm pairs alternated the original scalar trace and the batch in fresh
processes. Each activity i starting at 1 stored (i mod 11)/7 MB and requested
(i mod 13)/9 MB from a 10 MB recorder starting at 2 MB. Outputs matched
exactly. The original 256-row trace exceeded the 20,000-node JSON budget at
row index 172. Larger workloads therefore used independent 128-row traces,
retaining all results. Times include validation, conversion, evidence and
identity. Ratios are paired after/before percentiles. Memory is the median
peak BEAM process size sampled at 1 ms, excluding native and off-heap
buffers. Sampling can miss short peaks.

| Trace rows | Median µs before / after | Ratio p10 / median / p90 | MiB before / after |
| --- | --- | --- | --- |
| 1 | 93.20 / 92.21 | 0.966 / 1.002 / 1.019 | 0.040 / 0.040 |
| 128 | 4872 / 4862 | 0.979 / 0.997 / 1.005 | 0.271 / 0.271 |
| 160 | 6137 / 6090 | 0.984 / 0.999 / 1.008 | 0.271 / 0.657 |
| 2 × 128 | 9741 / 9737 | 0.974 / 1.000 / 1.026 | 0.657 / 0.658 |
| 32 × 128 | 163927 / 164772 | 0.957 / 1.011 / 1.033 | 9.158 / 9.129 |

The 5% median time budget held. End-to-end changes overlap ordinary variation.
The one-row medians differed by −0.99 µs. The extra prepared effects and
outcomes cost memory at 160 rows. Packed buffers add 16 input and 32 output
bytes per change. The isolated column including packing and unpacking took
0.163 → 0.253 µs for one change, 56.55 → 29.84 µs for 256 and
1013.5 → 524.3 µs for 4096. The empty normal NIF measured 0.118 µs.
A dirty-only trial added 19 µs to the one-row trace. The adapter therefore
bounds ordinary scheduler work at 256 changes, above the current trace
artifact limit. Larger standalone batches run the same code on a dirty CPU
scheduler. Release Rust measured 9.07 ns per interval and 14.94 ns per
atomic step across 13 runs of 1,000 × 4,096 updates.

Single clean/warm Mix build observations in seconds (default host Rust
1.101.0) were 1.43/0.41 → 6.94/0.49 for data storage and
6.02/0.59 → 13.89/0.63 for resources. Each clean build now compiles
the mandatory binding and its dependencies.

The [caller map](../packages/orbital_data_storage/README.md#portable-recorder-and-activity-traces)
covers the remaining Elixir computations. To roll back, revert the trace
switch, adapter and Mix compiler together with the library, registrations,
locks, consumer, checks and documentation. Rebuild and restart all workers
with matching binaries. No artifact rewrite is required.

### Host SGP4

The [adapter](../packages/orbital_sgp4/native/sgp4/src/lib.rs) owns resource
lifetimes, term and binary conversion, split UTC arithmetic, status bytes,
frame rotations, dirty scheduling and mixed catalogs. OEM interpolation
uses split TAI and stays outside SGP4. The adapter retains its own release
profile, compiler identity and lock. The host library has no dependencies.
Keep both MIT notices with copies of the translated source.

Run these checks from the root after provisioning the adapter's locked dependencies.
Git mode reads committed HEAD in a full checkout.

```sh
cargo +1.86.0 test -p orbital_sgp4_model --locked --offline
cargo +1.86.0 build --release --locked --offline --manifest-path packages/orbital_sgp4/native/sgp4/Cargo.toml
rustup run 1.86.0 tools/check_rust_consumers --sgp4
rustup run 1.86.0 tools/check_rust_consumers --sgp4 --git
tools/test --jobs 1 orbital_sgp4
```

The release comparison on arm64 macOS used Rust 1.101.0, OTP 29,
two schedulers and five warm pairs with alternating order. Both builds
used thin LTO and one codegen unit. The tables give separate medians
and the median of paired candidate/baseline ratios. The time and RSS
limits were 1.02, with 1.05 for scalar Elixir calls. Individual runs
can exceed those limits. These are local comparisons.

The Rust harness passed identical mean elements and offsets through
`black_box` on both sides. The original port copied one record per
independent sample and reused one mutable record per grid. The first
extraction missed the preparation budget by returning a record through
two large copies. Keeping ASCII flags as bytes, storing the epoch status
beside the coefficients and zeroing the record once removed the extra
copy on this build. Initialization still samples epoch zero.

| Host work | Before ns | After ns | Time ratio |
| --- | ---: | ---: | ---: |
| Prepare near-Earth | 376.5 | 379.7 | 1.009 |
| Prepare deep-space, nonresonant | 636.8 | 638.4 | 1.001 |
| Prepare half-day resonance | 763.6 | 766.9 | 1.006 |
| Independent near-Earth sample | 270.6 | 263.9 | 0.974 |
| Independent deep-space sample | 353.6 | 339.2 | 0.960 |
| Independent half-day sample | 1090.0 | 1073.0 | 0.984 |
| Half-day cursor sample | 430.7 | 430.6 | 1.000 |

The [catalog and mixed benchmarks](../packages/orbital_sgp4/README.md#propagating-a-packed-catalog)
used one warm-up and one measured pass per process. The [prepared
benchmark](../packages/orbital_bench/dev/benchmark_sgp4.exs) used TEME.
RSS includes ingestion and the VM. Packed output stays at 49 bytes per
sample. Prepared resources fell from 792 to 784 bytes, including split
UTC. The adapter borrows prepared coefficients and writes the same
two BEAM binaries. No grid crosses a second transport boundary.

| Ground work | Before s | After s | Time ratio | Peak RSS MB before / after | RSS ratio |
| --- | ---: | ---: | ---: | ---: | ---: |
| GCRF 30,000 × 1,440 | 6.941 | 6.901 | 0.995 | 188 / 187 | 0.999 |
| GCRF 500,000 × 1 | 0.204 | 0.193 | 0.950 | 591 / 591 | 1.000 |
| Mixed GCRF 31,000 × 1,440 | 7.092 | 7.062 | 0.996 | 715 / 724 | 1.016 |
| Prepared TEME 30,000 × 1,440 | 6.809 | 6.693 | 0.984 | 236 / 232 | 0.984 |

One million scalar calls took 0.377 → 0.368 s near Earth and
1.191 → 1.174 s for half-day resonance (paired ratios 0.967 and
0.986). A clean and warm Mix build took 5.07 and 0.67 s before,
5.31 and 0.67 s after. Adapter text stayed at 360,448 bytes.
Workspace tests in fresh target directories took 13.28 → 14.33 s
and warm tests 3.57 → 3.56 s. These single build observations
include local compiler caching.

Scalar, prepared and catalog results matched before and after over all
33 verification blocks in four gravity and mode configurations.
The comparison included first failures, malformed rows, shuffled and
repeated resonant samples, TEME, ITRF and GCRF. Sixteen alternating
extreme offsets required the same three native splits. A two-day SGP4
scenario produced identical ordered states locally and on each of two
loopback workers. This checks matching host builds and placement only.
The checked-in independent vectors remain the accuracy reference.
The optional full Python grid was unavailable.

To roll back, revert the model, adapter, both locks, workspace membership,
selection, example and CI changes together. Rebuild the adapter and restart
workers with matching builds. No fixture or data migration is required.

### Host attitude simulation

Call `run.prepare(&plant, &torque)` with the ordered vehicle and allocation
in `Model`. The plan borrows the validated torque model. Choose `NoLoad` for
wheel reactions alone or [Environment](../crates/orbital_attitude_simulation/src/forces.rs)
for gravity gradient, drag, solar pressure and constant body bias. Supply the
same locked inertia as the plant, signed spin in rad/s, positive solar radius
in km and nonnegative flux at one au in W/m². Ground supplies WGS 84 spin and
the IAU 2015 nominal solar values. Only the adapter reads unaligned native
bytes. Rust callers can pass slices or implement `RowSource` for immutable data.

A custom `TorqueModel` validates its tape requirements once and returns
`Loads` for each `Stage`. Use elapsed time, body-to-inertial rotation, body
rate in rad/s and optional interpolated forcing. Capture the time origin in
the model if needed. Rejected steps, repeated times, backward queries and
dense diagnostics must leave the model unchanged. The total in body N m
drives dynamics and inertial impulse. The optional channels are reserved
for the four built-in components. Keep these plant inputs out of decisions.

For a [measured run](../examples/attitude_simulation_consumer/src/measured.rs),
select `Mode::Measured` and call `Plan::simulate_measured` with fresh sensors,
estimator, controller and sink. Step and duration must round-trip through
integer scenario nanoseconds up to 2⁵³−1. Step is a multiple of the tick
period. Each hold needs a distinct interior midpoint, rounded down for odd
nanoseconds. Sample the gyro there using accepted dense output. At each
boundary advance physical wheel momenta, sample and deliver messages, update
the estimate, then observe or issue the next request. The example uses
whole seconds for the filter. The simulator also supports a short final
hold with an estimator that accepts that cadence.

The controller sees current estimate quality, dated wheel telemetry, timing
and optional reference. Only fresh inputs permit an active request. A
suppressed hold requires zeros. The terminal tick retains previous torques
and clips. The plant applies its own limits using true momentum. Diagnostics
and tracking statistics are evaluator truth. Keep component logs separate
and discard all provisional writes if any stage fails. The sensor model is
trusted to produce measurements. Sharing a hidden state handle with the
controller would invalidate the experiment.

The [fixed observation](../examples/fixed_observation_consumer/README.md) uses
this loop with a supplied identity hold, a minute navigator and two isolated
shadow assessments. The [combined check](feature_set/fixed_advisory_integration.md)
also uses the portable ordered projection and its recorder dependency.
A verified release can reach only the recommendation log. The host drives only simulated wheels. The ground witness
reconstructs motion independently, including the interval after an estimate
outage. Orbit freshness covers the decision clock only.

The [adapter](../packages/orbital_attitude/native/dynamics/src/lib.rs) borrows
the native-endian tapes and writes each node directly to two pre-sized BEAM
binaries. There is no second history. Each profile row costs 64 bytes and each
optional history row costs 8 × (31 + 3 × wheel count) bytes. The adapter rejects
histories above 512,000,000 bytes. It releases both binaries only on success.
The host simulator shares the ground limits of 64 wheels, one million intervals
per grid and ten million step attempts. The portable controller and Thumb
caller have no runtime dependency on the host simulator.

On macOS arm64 with eight cores, OTP 29.0.5, Elixir 1.20.4 and Rust 1.100.0,
we compared the integrated NIF at `74fcb79fb` with the extracted simulator
using the [paired rule](../packages/orbital_attitude/docs/dynamics_baseline.md#candidate-verdict).
Both builds used release thin LTO and one codegen unit, eight normal and
eight dirty CPU schedulers, and chunk one. Each workload ran in five fresh
alternating VM pairs. Times and sampled warm RSS are medians. Ratios are
medians of paired ratios.

| Workload | Kernel µs/scenario before → after | Kernel ratio | Wall ratio | p99 ratio | Cold ratio | Peak MiB before → after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| One disturbed day | 82,867.00 → 83,312.00 | 1.006 | 1.010 | 1.002 | 0.993 | 203 → 202 |
| 64 days | 94,899.19 → 95,664.72 | 1.013 | 0.999 | 0.987 | 0.999 | 399 → 400 |
| 1,024 acquisitions | 239.48 → 241.59 | 0.993 | 1.018 | 0.983 | 1.082 | 190 → 190 |
| Eight full histories | 128,468.00 → 128,087.62 | 0.993 | 1.004 | 1.003 | 1.006 | 554 → 551 |

All pairs were within the numerical budgets. Three verdicts remain open
under the reference variation rule. For one day the first cold reference
took 406 ms against 222–224 ms subsequently (31.5% variation, limit 12.5%).
Acquisition kernel and wall variation reached 7.20% and 5.95% (limit 5%).
Retain all samples. Repeat those metrics on a quiet dedicated host before
claiming a pass. The remaining local metrics passed.

All ordered digests and same-placement ETF sizes matched. One additional
pair per multi-case workload on two loopback workers gave warm batch wall
times of 2,592 → 2,655 ms, 117 → 120 ms and 436 → 444 ms respectively.
These descriptive observations leave the existing
[per-process memory question](../packages/orbital_bench/dev/attitude_trial.md#host-measurements-and-budgets)
open. Worker loss and incompatible builds remain failures.

A separate counting allocator inside the decoded NIF call, excluding BEAM
binaries and term conversion, measured six allocations requesting 908 bytes
before extraction for four wheels. The candidate used seven requesting 940
bytes for an acquisition and eight requesting 1,420 bytes with six plates.
The latter figures were identical for 300 and 86,400 holds. The extra storage
is a mutable momentum copy and prepared plates. The [allocation test](../crates/orbital_attitude_simulation/tests/allocation.rs)
checks duration independence without a VM.

All 51 [ground cases](../packages/orbital_attitude/docs/dynamics_baseline.md#reproduce-the-traces)
retained their fingerprints or failure outcomes. A separate release Cargo
replay of exported native inputs matched profile and history bytes, final
wheel momentum and summary bits for all 34 successes and two additional
disturbed arcs of 300 and 86,400 seconds. The export was a one-time check.
The permanent [Rust replay](../crates/orbital_attitude_simulation/tests/replay.rs)
uses the frozen short cases and the published cross-profile tolerances.
Set `ATTITUDE_EXACT=1` on a matched build to check step counts too.

The first extraction left separate calls for both packed row readers in the
release image. Inline hints removed these calls. Two prepared-input sweeps
in reverse order measured the integrated, initial extracted and revised NIFs
at 92.80, 96.67 and 93.12 ms per full day and 125.59, 132.78 and 130.94 µs
per acquisition. Each VM ran ten rounds of one day or 30 × 16 acquisitions.
Medians exclude the first round in each VM. In the initial extraction the
acquisition kernel and cold reference variation exceeded the published limits
even after ten pairs. That trial gave no verdict for those metrics.

An earlier Rust 1.101.0 release comparison using the same inputs and pre-sized
buffers measured typed f64 and packed byte sinks at 93.11 and 116.90 µs per
acquisition and 92.75 and 93.21 ms per day. Code generation, allocation and
scheduling differ between paths, so the differences do not isolate encoding cost.

On Rust 1.100.0 a fresh target and immediate repeat of locked offline workspace
tests took 14.75 / 3.22 s before and 15.60 / 3.33 s after. With dependencies
built, attitude package compilation after `mix clean` and on a warm repeat
took 7.16 / 0.59 s before and 7.50 / 0.61 s after. These single pairs describe
build cost only.

To roll back independently of the portable controller, revert the host
simulation extraction, adapter, manifests, locks, inventory, selection,
consumer and documentation together. Rebuild dynamics, restart workers on
matching builds and repeat the exact ground cases and distributed checks.
Retain build and checkpoint segregation. No fixture or result migration is needed.

### Prepared body ephemerides

The [standalone example](../examples/body_gravity_consumer/README.md)
evaluates supplied geometric Sun and Moon coefficients at recorded integration
stages. The [ground adapter](../packages/orbital_astro/native/ephemeris/src/lib.rs)
decodes the same immutable records once per eligible list in `Ephemeris.batch/2`.
It returns ordered positions or states, preserving the original epoch term in
coverage errors. Lists under 32 rows, other enumerables, integers beyond
±2⁵³ and arithmetic exceptions use the scalar evaluator. The same applies
to other handle types, unsupported outputs and terms that fail adapter
decoding or source validation, including malformed edited records.
[Batch tests](../packages/orbital_astro/test/orbital/astro/environment/ephemeris_batch_test.exs)
check native results directly for prepared SPK and analytic handles.
Ground preparation retains file validation,
source selection, sign, rotation, derivative preparation and identity. No native
resource is stored in a prepared handle. Remove the batch dispatch to roll back.

`Source::new` accepts a resolved partition with explicit endpoint flags. A
shared boundary belongs to exactly one piece. Each grid contains its original
origin and step, signed first retained index and only the selected records.
For ascending [NAIF type 2 or 3](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/IDL/req/spk.html)
component arrays, supply `(0..x.len()).rev().map(|i| [x[i], y[i], z[i]]).collect()`
after applying signs and axes. Supply prepared velocity separately for states.
Type 3 velocity can differ from the position derivative. A position-only source
refuses a state request. Geometric queries use target minus observer in km,
km/s and absolute TDB seconds past J2000. They apply no light-time correction.

Only Earth-relative EME2000 sources can bind the geocentric view. The Sun
query also requires target 10. `ThirdBody` interleaves queries and differential
gravity in caller order. For shared setup, pass all requests in order to
`StagePlan::new`, bind the model and Sun once and provide one vector per unique
slot. Evaluate before any force and reuse that stage for both calls. The first
setup error wins. Direct calls instead stop at the first failing body.
The [kernel](../crates/orbital_astro_ephemeris/src/third_body.rs) uses the
[closed form for differential acceleration](https://ntrs.nasa.gov/api/citations/19710023203/downloads/19710023203.pdf#page=68)
between squared range ratios 0.25 and 4 inclusive. It uses direct subtraction
outside this interval. Independent checks cover high-precision direct values,
gradients, JPL coordinates, Orekit states and scalar stage replay.
[Prepared environmental arcs](#prepared-environmental-arcs) compose these
models without coupling the ephemeris library to the adaptive solver.
Each stage borrows stack storage. Variational dispatch and conversions
from other time scales remain in Elixir.

Seven alternating fresh-process pairs on arm64 Darwin, OTP 29.0.5 with two
schedulers, Elixir 1.20.4 and Rust 1.100.0 compared the original public batch
to the new one, including transfer and result construction. For 10,000 rows
the median time in milliseconds changed as follows.

| Prepared input | Position, scalar → batch | State, scalar → batch |
| --- | ---: | ---: |
| Analytic Sun | 6.52 → 0.86 | 12.24 → 1.62 |
| DE440 Moon | 7.44 → 0.86 | 13.92 → 1.64 |
| DE440 Sun | 13.63 → 1.02 | 25.76 → 2.17 |
| DE440 Sun, 29 million second window | 13.65 → 1.03 | 25.81 → 2.19 |

At 32 rows median paired ratios ranged from 0.164 to 0.451. At one and
ten rows the scalar fallback ratios ranged from 0.998 to 1.061. Very long
windows with sparse queries may still spend more time decoding than evaluating.
The adapter decodes all retained records once per call. On this host each
record occupied 64 bytes plus 24 per coefficient triple. Median peak RSS
across the entire benchmark process was 121 MB before and 116 MB after.
Process startup, loading and the scalar module replacement contribute to
these peaks. They do not measure allocation by the evaluator alone.

### Prepared drag and solar pressure

Add `orbital_astro_surface_forces = { git = "<repository URL>", rev = "<commit>" }`
to a downstream Cargo project. The [example](../examples/surface_forces_consumer/src/main.rs)
uses only the public library and three supplied stages. It resolves trajectory,
orientation and J2 transitively. Build with Rust 1.91 or later. After provisioning
the dependency and lock, run `cargo run --locked --offline`.

- `drag::ExponentialDrag::new(DragInputs)` takes a spherical radius, signed
  rotation rate about inertial +Z, reference altitude, density and scale height,
  mass, drag area and Cd. Altitudes and radii use km. Density uses kg/m³,
  mass kg and area m². Relative velocity is spacecraft minus rotating air,
  in km/s. The force opposes that vector. Zero density or speed gives zero
  acceleration. Negative altitude is invalid. The density slope is per km.
- `pressure::CannonballPressure::new(PressureInputs)` takes pressure in Pa
  at the stated reference distance, both radii in km, mass, pressure area
  and Cr. Supply geometric Sun position in km, Earth-centred EME2000, at
  the spacecraft instant. Use the same target 10, observer 399 stage slot as
  third-body gravity. Resolve coverage and convert the absolute model epoch
  to TDB once upstream. An absent Sun must fail before calling the law.
- Both return km/s². Partials use output rows and input columns at fixed
  Sun, with a separate Cd or Cr derivative even at zero coefficient.
  Pressure has no velocity dependence. The variational calculation uses
  squared range times range, so its acceleration can round differently.
- Earth alone masks a uniform apparent disk. Inside either sphere or on its
  surface is invalid. A wholly more distant Earth is clear. Ambiguous
  depth fails. [Force geometry](../crates/orbital_trajectory/src/force_shadow.rs)
  uses `force_shadow::Disks` with named `DiskRadii` in km. It shares the
  angular lens with the checked `foreground` path for event and resource
  geometry. Lighting gates on the dot product of unit directions.
  Switching divides the original dot by the product of
  ranges and uses sine differences for the nested branches. Keep the signed
  outer, umbra and antumbra margins in that order, negative inside.
  The integrator owns bracketing, refinement, endpoint handling and restarts.

`AtmosphericDrag.evaluate/4` and initial `TwoBodyDrag` evidence use one
bounded native call for float vectors and the constant-rate exponential
preset. Integer vectors, unsafe integer inputs, custom density callbacks,
body-frame drivers and MSIS stay scalar at this boundary. OTP retains
selection, span checks, model labels, density product, weather and retry.
The optional empirical kernel is unchanged. The stage callbacks remain
independent Elixir references. The [full arc](#prepared-environmental-arcs) shares
stage data and locates contacts inside the solver.
Fixed-step propagation and multiple occultors stay with Astro. Burn dynamics,
variational and fleet propagation retain mass changes and state transitions.
Roll back by routing evidence directly to `terms/4`, then removing the
binding and rebuilding workers together. No artifact or checkpoint migration.

For combined propagation, `orbital_astro_forces` implements `Dynamics`
through `orbital_astro_numerical::ordered`. A single force receives no
shared data. Bind the shared Sun with `StagePlan::bind_sun`, call
`StagePlan::evaluate` once at the supplied TDB instant, then pass
`BoundSun::position(&stage)?` to pressure. See the
[ordered example](../examples/body_gravity_consumer/src/dynamics.rs).
Direct sums start with the first acceleration. Shared setup
runs first and sums start at positive zero. Stop on the first error.
The laws have no clock or cache and permit repeated or nonmonotonic stage
times. Keep custom UTC leap handles on the scalar path. Direct pressure
honors them but shared position setup ignores them.

The fast drag callback maps both density and acceleration arithmetic
failures to `{:environment_provider_error, :atmosphere_density_arithmetic}`.
Negative altitude maps to `{:invalid_state, :altitude_km}`. Map pressure
inside and depth errors to `:observer_inside_occultation_body` and
`:occultation_depth_order_unresolved`. Pressure arithmetic during a sample
and overflowing ordered sums yield `:numerical_overflow`. Evidence instead
retries scalar on a nonfinite drag acceleration to preserve raised errors.

Reproduce the [stage fixture](../crates/orbital_astro_surface_forces/tests/stages.csv)
from the repository root. The temporary prefix receives both full traces, a
contact grid and a compact CSV. Use a fresh directory for each run.

```sh
export SURFACE_TRACE="$(mktemp -d)/stages"
(cd packages/orbital_astro && MIX_ENV=test mix run dev/surface_forces.exs)
cargo test --locked --offline --release -p orbital_astro_surface_forces -- --include-ignored
tools/test --jobs 1 --only-changed orbital_astro -- --include integration test/orbital/astro/force_models/drag_evidence_test.exs
```

The two 6,000 s scalar arcs start at TDB seconds 0 and 820497600 from J2000.
The state is (7000, 0, 0) km and (0, 7.55, 0) km/s. Use 250 kg, each
area 2 m², Cd 2.2 and Cr 1.3. Order point gravity, exponential drag,
Sun then Moon differential gravity and pressure. Use Earth GM 398600.4418
km³/s² and Sun and Moon GM 132712440041.27942 and 4902.80011845755
km³/s² from gm_de440.tpc. The first arc uses prepared
analytic fits and the second the DE440s excerpt. Use 3.89e−12 kg/m³ at
400 km, scale height 60 km, rotation 7.292115e−5 rad/s, Earth and Sun
radii 6378.1363 and 695700 km, and 1361/299792458 Pa at 149597870.7 km.
DOP853 retains up to 4096 steps with a 60 s maximum and output spacing.
The CSV records controller counts, endpoint states, four contact times per
arc and stages on either side. The same-host full replay compares float
bits. The committed sample requires exact shadow branches and margin signs,
2e−13 relative tolerance plus absolute allowances of 2e−13 for lighting,
its gradient and margins and 2e−23 for pressure and its derivatives.
The [SI reference](../crates/orbital_astro_surface_forces/tests/drag_reference.py)
regenerates drag.csv. Pressure uses the first three shared-Sun
[Orekit cases](../packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_srp/spots.csv),
independent area quadrature and finite differences.

### Static gravity

Run these from the root after provisioning the optional adapter dependencies.
The default ground path works without building or loading the NIF.

```sh
cargo test -p orbital_astro_gravity --locked --offline
tools/check_rust_consumers
packages/orbital_astro/native/gravity_field/build
tools/test --jobs 1 --only-changed astro -- --include integration test/orbital/astro/force_models/gravity_packed_test.exs test/orbital/astro/force_models/tidal_gravity_test.exs
ORBITAL_GRAVITY_NIF="$PWD/packages/orbital_astro/native/gravity_field/target/release/liborbital_gravity_field" tools/test --jobs 1 --only-changed evidence -- test/orbital/gravity_field_test.exs
(cd packages/orbital_astro && ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/gravity_field.exs)
```

The host library allocates during preparation. Defer a portable version
until a target caller has a storage budget and a verified square root.
Ground keeps Elixir preparation, the optional load step and scheduler split
at packed degree 122. Invalid radius and overflow of the squared distance
now give the same argument error as a singular position. Elixir maps that
error to `{:error, {:invalid_state, :position_km}}`.

On an Apple M1 Pro, macOS 26.6.2, Rust 1.100.0, Erlang 29.0.5 and Elixir
1.20.4, all 24 complete synthetic tables matched byte for byte, including
30×12 and 360×360. Exact sampled outputs agreed locally and on two
loopback workers. Signed zeros in sparse inputs and different subnormal
profiles can invalidate byte comparisons. The independent synthetic Orekit
checks use noncentral relative errors below 1e-12 for acceleration and
1e-10 for the gradient. The degree-360 scalar potential oracle requires
both below 2e-11. Retain the [reference conventions](../packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/README.md).

For the scalar comparison, use the synthetic field generator from the
ground benchmark. Evaluate both layouts at (6800 + i mod 128, 1050, −720)
km and repeat on the positive z axis at 6800 + i mod 128 km. The host
baseline compiled the original loop in a separate optimized Rust library
with borrowed bytes and a plain error type. The new caller uses `packed`.
Both borrow the same tables. Each series used one warmup and seven passes.
The table gives median ns per call over four alternating before/after
series, ordinary positions. Host passes used max(40, 1200000/max(16,D²))
calls, ground passes max(100, 3000000/max(16,D²)). Ground includes the
Elixir wrapper, tuple conversions and scheduling with one normal scheduler.
Host and ground harnesses differ, so subtracting them only estimates
boundary cost.

| Degree | Host acceleration old / new | Host partials old / new | NIF acceleration old / new | NIF partials old / new |
| ---: | ---: | ---: | ---: | ---: |
| 2 | 29 / 30 | 79 / 80 | 138 / 147 | 228 / 245 |
| 8 | 136 / 138 | 323 / 322 | 244 / 258 | 470 / 489 |
| 20 | 600 / 599 | 1311 / 1329 | 719 / 727 | 1470 / 1499 |
| 70 | 6384 / 6368 | 12920 / 13001 | 6555 / 6627 | 13287 / 13309 |
| 120 | 18563 / 18425 | 36195 / 36545 | 18918 / 19075 | 36889 / 37062 |
| 121 | 18983 / 18738 | 36922 / 37074 | 19382 / 19071 | 47529 / 48395 |
| 122 | 19046 / 19088 | 37867 / 37656 | 28443 / 27122 | 49724 / 49353 |
| 123 | 19422 / 19443 | 38402 / 37916 | 26505 / 30293 | 48866 / 48609 |
| 180 | 41445 / 41706 | 80331 / 79851 | 50865 / 54665 | 93305 / 93515 |
| 360 | 168571 / 167466 | 317727 / 323772 | 182030 / 183005 | 334985 / 354950 |

The investigation limits were 3% at degree 70 and above and 10% below.
The NIF medians above rose 14.3% and 7.5% for acceleration at 123 and
180, and 6.0% for partials at 360. Degree-123 acceleration ranged from
25.8–36.0 µs before and 25.8–111.7 µs after. In 20 further alternating
passes per build across two worker placements, acceleration at 122 rose
8.0% at ordinary positions and 0.3% at the pole. At 123 it rose 3.7%
at ordinary positions. Polar partials at 121 rose 4.1%, while ordinary
partials at 122 fell 4.4%. Polar partials at 123 fell 0.8% and
ordinary partials at 360 fell 0.4%.
Polar acceleration at degree 2 rose 4.0%. The unchanged loop, overlapping
ranges and mixed directions near the scheduler cutoff suggest scheduling
variance. The repeated host medians at degrees 2–360 stayed within the
limits. At degree zero, outside the performance grid, host
acceleration rose from 11.5 to 12.9 ns with the additional validation.

Crossing from packed degree 122 to 123 added about 8 µs for acceleration
and 11 µs for partials, including the extra harmonic work. Degree-360
partials took about 0.34 ms here. The [Erlang guidance](https://www.erlang.org/doc/apps/erts/erl_nif.html#long-running-nifs)
of about 1 ms requires checking slower workers and tail times before
changing the scheduler split.

At degree 360 the two layouts stream 4,207,888 and 9,516,408 bytes per
call, about 25 and 29 GB/s of table reads at the host medians. These
rates include cache hits. A future position batch could reuse rows.
There is no native batch here. A degree-70 four-item, two-hour
`propagate_many` with STMs took 86.24 / 75.91 ms. Day-long DOP853 runs
without / with STM took 10.85 / 41.79 ms before and 10.37 / 41.70 ms
after at degree 20, 71.72 / 223.56 and 73.55 / 220.75 ms at degree 70.
Recorded states and matrices were identical. These local samples do
not establish a speedup.

Median preparation times for both layouts in ms follow. Ground preparation
includes the retained coefficient digest. Packing alone measures an
additional call on prepared columns. The host starts with normalized
pairs and builds the byte vectors directly. There was no standalone
preparation before extraction.

| Degree | Elixir unchanged | Native unchanged | Packing unchanged | New host |
| ---: | ---: | ---: | ---: | ---: |
| 20 | 1.75 / 1.86 | 1.81 / 2.24 | 0.18 / 0.19 | 0.038 |
| 70 | 24.06 / 23.78 | 25.65 / 25.86 | 2.16 / 3.33 | 0.378 |
| 120 | 93.23 / 92.35 | 95.70 / 88.89 | 5.11 / 7.14 | 1.09 |
| 360 | 1133 / 1262 | 1191 / 1294 | 84.4 / 93.4 | 3.88 |

Peak RSS from `/usr/bin/time -l` was 1,076 / 1,096 MB for the ground
series and 70 MB for the standalone preparation and byte comparison.
The first three columns compare two runs of unchanged Elixir code.
Allocation and garbage collection can affect these samples. Packing at
70 ranged from 1.95 to 3.46 ms across runs and at 120 from 4.83 to
8.80 ms. At 360 the second native series ranged from 1.24 to 2.74 s.
Three serial clean/warm builds
gave median seconds of 2.131/0.033 before and 2.209/0.033 after for
the offline workspace, 4.172/0.051 and 4.146/0.058 for the optional
release adapter. Its text segment stayed at 344,064 bytes.

For rollback revert the static library, adapter, both lock changes,
inventory, selection, tests and guidance together. Rebuild the optional
library where used, restart all workers with matching builds and rerun
the references. No checkpoint or field migration is required.

### Host astronomy libraries

On an Apple M1 Pro with macOS 26.6.2 and Rust 1.100.0, the median of
three serial clean/warm pairs gave these wall times in seconds. Each Cargo
operation started with a fresh output directory. Mix used package-local
`mix clean` with dependencies present, then two compiles with warnings as
errors. Coverage used `cargo clean` followed by two runs of its build script.

| Operation | Before clean / warm | After clean / warm |
| --- | ---: | ---: |
| Workspace tests | 12.452 / 2.471 | 13.038 / 2.582 |
| Clippy | 1.393 / 0.069 | 1.360 / 0.068 |
| Documentation | 0.670 / 0.058 | 0.745 / 0.073 |
| Thumb library check | 0.399 / 0.026 | 0.412 / 0.032 |
| Astro Mix compile | 8.176 / 0.546 | 8.202 / 0.529 |
| Attitude Mix compile | 7.100 / 0.626 | 7.245 / 0.634 |
| Coverage | 3.937 / 0.050 | 3.926 / 0.049 |

Documentation now includes three additional libraries. Warm Thumb selection
adds a shell helper and took 6 ms longer for the same six libraries.
A standalone release caller recorded three binary64 values per iteration
for 500,000 varying inputs per case. All recorded bytes matched. Median
nanoseconds per call including storage across seven runs after warmup were
42.28 to 42.18 for Earth rotation and celestial axes, 84.96 to 84.01 for
J2 position and 97.98 to 91.41 for disk visibility. These local samples
establish no speedup. The adapter interfaces and data movement did not change.

All six dynamic libraries changed hashes with the new crate paths.
Sorted demangled text symbols matched. Earth orientation gained 64 bytes
in the spans containing NIF initialization and error formatting. Other
text sizes matched. A temporary orientation edit triggered reinstallation.
Restoring the source and rebuilding in the same Mix root reproduced the
original post-move bytes. Cleaning Astro preserved standalone, attitude
and optional outputs.

For rollback, revert the host move, checks, inventory and guidance together.
Restore all three package-local locks and adapter paths, rebuild all seven
callers and repeat the affected tests and target checks on matching workers.

### Earlier portable migration

Median wall time in seconds across three runs before and after moving five
libraries to `crates/` on an Apple M1 Pro, macOS 26.6.2, Rust 1.100.0.
Each clean Cargo run used a fresh output directory. For attitude, dependencies
were present. Each `mix clean` was followed by two `mix compile --warnings-as-errors`
runs.

| Operation | Before clean | After clean | Before warm | After warm |
| --- | ---: | ---: | ---: | ---: |
| Workspace tests | 12.085 | 13.219 | 2.498 | 2.571 |
| Clippy | 1.386 | 1.387 | 0.069 | 0.081 |
| Documentation | 0.678 | 0.683 | 0.059 | 0.063 |
| Four target links | 5.033 | 6.015 | 0.123 | 0.109 |
| Attitude Mix compile | 7.420 | 7.373 | 0.671 | 0.619 |

Clean target links varied from 5.027 to 7.721 seconds after the move.
A second series of three clean links had a median of 5.080 seconds.
Warm link and Clippy differences were at most 14 ms. These samples establish
local costs only. The four raw target images matched byte for byte after
removing ELF metadata. Both emulated profiles replayed 433 rows exactly.
Moving the controller changed its crate hash in mangled symbols. The
dynamics library retained all 729 demangled text symbols and the same text
size, with different link order and branch offsets. Editing the core changed the installed library on the next Mix
compile. Restoring the source reproduced the post-move bytes. Cleaning
attitude preserved the standalone and Earth orientation outputs.

To roll back, revert the layout, consumer checks, selection and documentation
together. This restores the package-local member paths and previous root lock.
Rebuild the adapters and rerun the affected tests and target trial. Keep
workers on matching builds. No fixture or API migration is required.

### Thermal network replay

The [host library](../crates/orbital_mission_analysis_thermal/src/lib.rs)
takes a validated network of 1–32 nodes, up to 496 unique ordered pairs
(i < j) and 16 heaters. Preserve declaration order. Use J/K for capacity,
K for temperatures and bands, W/K for conductance, W/K⁴ for exchange and
emission coefficients including σ. For each row provide signed heat in W
excluding heaters, extra sink conductance, emission, operating flags and
heater enable flags. The [ground guide](../packages/orbital_mission_analysis/docs/mission_planning/thermal_network.md)
defines the physical model and the numerical limits of interpolation.

1. Call `Network::new` with tolerance in K and a trial budget, then
   `initial` with time, temperatures and latch states. Supply contiguous
   [start, end) seconds from one declared epoch. Split at every declared
   change. The endpoint state belongs to end. Zero time holds latches at
   zero load.
2. Call `preview` before the same interval's electrical step. T ≤ on sets,
   T ≥ off clears and a disabled switch holds memory with zero draw.
   Hold watts for the full interval. Subtract them from generation less
   other loads. Signed store change before losses is net W × seconds / 3600
   in Wh. Keep SOC fractional. Use start temperatures for battery and
   array inputs. Add signed cell heat in J divided by positive duration
   to the designated node. Independent recorder traffic uses bits and
   net bit/s on the same timeline.
3. Call `advance` with prepared forcing. It samples again from the same
   start state. Commit the candidate electrical state only on success.
   No implicit iteration or one-row lag is required. For prepared histories
   use `replay` and resume from the returned terminal state at a row boundary.
   Inserting new sample times can change controller behavior.
4. A batch returns one report per committed row and the zero-based index
   of any stop. Missing forcing, invalid data and integration exhaustion
   are distinct. A negative margin is evidence of a violation and permits
   continued integration. First crossings use seconds from the declared
   epoch. Outside duration is cumulative. Equal margins keep the earlier
   method. Rust selects the first declared node on ties. Ground reports
   retain map-key order (lexicographic binary node IDs for these small maps).
   For matching tied reports select by ID among equal minima, preserving
   declaration order for the numerical calculations. Counts include two
   accepted half steps per successful doubled trial, with separate rejected trials.

The [external example](../examples/thermal_network_consumer/README.md)
checks the sampled convention and restart. The shared fixture compares
the retained Elixir solver and Rust against frozen step counts, temperatures,
extrema, losses, crossings and heater decisions. Tests also use independent
closed-form conduction and radiation. Preserve binary64 operation order
and exact discrete decisions. For different host math libraries, check
analytic decay and projected view terms to 1e-12 relative or 1e-12 absolute
when near zero. Do not mix builds in a replay.

The ordinary runner replaces Elixir thermal computations on the
[eligible subset](../packages/orbital_mission_analysis/docs/mission_planning/thermal_network.md#batch-replay).
The optional platform separately reuses its extracted SDIRK, switch,
surface and dense kernels. It still stops at new violations for scalar
evidence. An invalid in-loop thermal solve also hands the row to the
scalar integration fallback. To roll back, revert the host member, both adapter changes,
runner hook, Mix compiler, workspace and consumer registrations and locks
together. Rebuild and restart all workers on the matching revision.
Report and checkpoint formats are unchanged.

#### Measurement setup

The matched case uses one stationary hold with 1,440 intervals of 60 s.
Start every 1,000 J/K node at 280 K with a 0.2 W/K link to a 280 K sink.
Connect consecutive nodes by 0.4 W/K, adding 0.01 m² of exchange area per
edge in the radiative runs. Apply 1 W at the first node. Give the second
node a 310 K operating ceiling for quiet runs and 280 K for dense runs.
Use 1e-5 K and 1,024 trials. The extra case adds a 10 W heater at 280/285 K
with a constant-generation battery. The ordinary runner includes callbacks,
pairing, checks, conversion and report construction. The standalone release
loop consumes each report immediately. The adapter column times preparing
and returning chunks, excluding the runner's evidence fold. Its difference
from Rust includes chunk setup, packing, return conversion and scheduling.

Warm whole-run medians in ms. Ratios divide scalar time by batch time.
The bracket uses nearest-rank p10/p90 times in opposite directions from
five repetitions per case, so it shows the observed range. It is not a confidence
interval. Each process first ran one warm-up.

| Nodes / forcing / screen | Compact before → after | Ratio [low, high] | Detailed before → after | Ratio [low, high] | Rust / adapter (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| 4 / linear / quiet | 64.39 → 20.22 | 3.18 [3.13, 3.30] | 62.02 → 23.32 | 2.66 [2.58, 2.68] | 3.71 / 3.97 |
| 4 / linear / dense | 70.69 → 19.07 | 3.71 [3.67, 3.73] | 62.90 → 22.77 | 2.76 [2.67, 2.82] | 4.21 / 4.04 |
| 4 / radiative / quiet | 64.58 → 19.39 | 3.33 [3.25, 3.39] | 62.95 → 22.39 | 2.81 [2.21, 2.91] | 3.29 / 4.00 |
| 4 / radiative / dense | 71.12 → 19.54 | 3.64 [3.58, 3.71] | 66.42 → 23.11 | 2.87 [2.84, 2.90] | 2.86 / 4.12 |
| 16 / linear / quiet | 541.72 → 78.96 | 6.86 [6.77, 6.89] | 428.08 → 92.91 | 4.61 [4.55, 4.67] | 13.92 / 17.56 |
| 16 / linear / dense | 555.24 → 78.36 | 7.09 [7.04, 7.18] | 528.67 → 93.87 | 5.63 [5.55, 5.75] | 13.94 / 17.74 |
| 16 / radiative / quiet | 555.32 → 82.00 | 6.77 [6.70, 6.80] | 431.89 → 97.64 | 4.42 [4.37, 4.56] | 17.25 / 20.76 |
| 16 / radiative / dense | 568.42 → 82.48 | 6.89 [6.84, 6.96] | 440.09 → 95.59 | 4.60 [4.48, 4.76] | 17.44 / 21.02 |
| 4 / heater | 70.58 → 23.56 | 3.00 [2.94, 3.02] | 64.61 → 27.30 | 2.37 [2.31, 2.41] | — / 3.83 |

On this ARM64 host with Rust 1.100 and OTP 29 the ordinary path consumed
all 1,440 rows through the new adapter in each case. All 27 matched report
digests agreed, including the optional platform runs. For 16 nodes the
adapter costs beyond the Rust loop were roughly 3.5–3.8 ms (17–21% of adapter
time). The first standalone four-node trial was unusually variable
(2.97–6.55 ms) and cannot isolate conversion cost. The adapter-only probe
feeds temperatures and latches between chunks. Whole-run comparisons also
carry all prior limit evidence.

The platform binds fixed coefficients and bands once per segment. It
retains the linear factor cache and reuses the rates at identical Newton
starting points. Compact screens omit rejected heat and first crossings.
Two runs per library in original, extracted, extracted, original order
gave ten warm samples per case. Across the eight unpaired cases the
four-node medians were 2.19–2.59 ms originally and 2.10–2.40 ms after
extraction. Sixteen-node medians were 13.02–17.03 and 12.51–16.78 ms.
Matched ratios of extracted to original medians ranged from 0.929 to
0.985. Most observed ranges overlap, so small differences are uncertain.

Peak RSS across ordinary cases was 193.4 MB before and 172.3 MB after.
Separate Rust and adapter processes peaked at 2.1 and 115.7 MB including
their runtimes. The two 32 × 32 binary64 LU buffers use 16 KiB. The
adapter returns at most 128 rows with 32 nodes, four bounds per node and
16 switches. The detailed runner still retains its requested samples.
Compact batches exchange higher transient heap use for lower solve time.
These are single-host measurements. The integration test uses two local
BEAM peers with fleet worker counters, a lease bank on each peer, reversed
placement, deterministic report bytes and corrected retry after missing
inputs. It checks batch dispatch and settlement on both peers.
It provides no physical multi-host timing.

## Maneuver budget replay

[Budget.evaluate/2](../packages/orbital_maneuver_design/lib/orbital/maneuver_design/budget.ex)
sends one ordered batch to the shared ManeuverDesign binding on a dirty CPU
scheduler. The [host library](../crates/orbital_maneuver_design_budget/src/lib.rs)
ports sizing, margin arithmetic, duty windows, impulse history and capacity
from Elixir. It reuses [fixed propulsion](#fixed-propulsion) for the checked
operating point and a single balance charge per demand. The
[standalone example](../examples/maneuver_budget_consumer/README.md) needs
only `orbital_maneuver_design_budget` as a direct dependency.

Supply a fresh balance and caller-ordered modes. Use one dense index per
physical unit across modes and one token per distinct burn identity. Pass
demands in mission order with zero-based entry indices. Each plan is sorted
by its split epoch on the ground. A repeated entry index accumulates duty
time. A new index resets it. A finite burn charges seconds times flow and
must start within the larger of 0.001 kg and one part per million of current
mass. An impulse is repriced in m/s against the current mass. Inferred times
do not establish minimum impulse or continuous firing compliance.

OTP admits margin policy, validates records independently, binds the engine
and digest, and formats and checks the report. The first decoding error is
deferred with its applicable duplicate and finite mass checks. This preserves
the earlier exhausted prefix even if the suffix is invalid. A hardware limit
failure still debits mass. Exhaustion leaves unit totals and mass untouched
and ends replay. Retry the complete input after loss. No durable state or
automatic retry is added.

The [sizing functions](../crates/orbital_maneuver_design_budget/src/sizing.rs)
retain the fourth-order series strictly below 1e-4 for Δv divided by exhaust
speed and usable mass divided by floor mass. At the switch, direct exponential
subtraction and logarithm can lose about 1e-12 relative precision. Compare
well-conditioned costs and capacities within 2e-12 relative across math
profiles and subtractive shortfalls within 1e-9 m/s on the transfer case.
Decisions must match exactly. The same-build controls matched every prior
binary64 bit. Calculated integers now serialize as floats. Raw allocation
inputs are unchanged. Exact integer inputs and intermediates must stay
within 2^53. Invalid mass bounds return `:invalid_system` and out-of-range
demand arithmetic returns indexed `:invalid_quantity`.
The binding checks the balance, every operating point and every unit rating
before reporting entry errors, so an inconsistent point or negative rating
in an unused mode of a hand-built system also gives `:invalid_system`.

Run `cargo test --locked --offline -p orbital_maneuver_design_budget` and
`tools/check_rust_consumers`. The [ground cases](../packages/orbital_maneuver_design/test/budget_test.exs)
check the catalog-bound transfer against vis-viva and a separate half-period
coast, finite mass within 1e-9 kg, and duration times flow within 1e-12 kg.
The [integration test](../packages/orbital_maneuver_design/test/injection_workers_test.exs)
compares reports, plan terms and JSON on two loopback peers, swaps placement
and repeats a lost refusal after observing worker exit.

Nine warm samples on an Apple M1 Pro with OTP 29 and Rust 1.100 used the
same inputs in rotated order. Times include report validation and exclude
plan solving. Memory is median BEAM process growth over the repeated calls,
excluding native allocations. Heap sizing depends on collection timing.

| Workload | Original Elixir | Split Elixir | Host replay through OTP | Original → final bytes |
| --- | ---: | ---: | ---: | ---: |
| 20 four-unit allocations | 399 µs | 408 µs | 412 µs | 178120 → 196368 |
| 1000 four-unit allocations | 18.78 ms | 19.23 ms | 19.32 ms | 3829432 → 8674408 |
| Finite raising plan | 112 µs | 115 µs | 140 µs | 55696 → 55712 |
| Station plan | 254 µs | 262 µs | 305 µs | 607096 → 287528 |

The external release loop took a median 54 ns per demand at 1000 rows,
excluding ground conversion and validation. Ground latency and large-batch
heap growth increased. One shared library keeps the same Mix compiler and
loader count but changes to either calculation rebuild the binding. Clean
builds took 3.92 s for targeting alone and 4.01 s combined. Both unchanged
builds took 0.08 s. The library grew from 542208 to 616768 bytes.
To roll back, restore the split Elixir replay and sizing helper, then revert
the binding, member and discovery entries together. Recheck report spelling
and peer identity before comparing stored bytes.

## Maneuver targeting

[Orbital.ManeuverDesign.solve/2](../packages/orbital_maneuver_design/lib/orbital/maneuver_design.ex)
drives the [host corrector](../crates/orbital_maneuver_design_targeting/src/lib.rs)
for both impulses and finite burns. This ports the Elixir correction loop.
The caller evaluates the seed and then each requested point. The mandatory
[adapter](../packages/orbital_maneuver_design/native/maneuver_design/src/targeting.rs)
takes all physical residuals and gradient rows in one call per evaluation.
An immutable request holds a single search direction and its current trial.
Elixir retains the accepted observation, history, original bound terms,
failure reasons and propagation timing. No NIF calls into the VM. This keeps
custom observables, schedule checks and variational propagation in their
existing order without serializing an expanding history at each step.

The solver multiplies each gradient by its control scale before dividing
by goal tolerance. It uses ordered binary64 products and sums from zero.
Column-pivoted modified Gram-Schmidt reorthogonalizes each remaining column,
keeps the first maximum on ties and rejects pivots at or below 1e-12 of
the largest original column norm. Wide systems use the transpose for the
minimum scaled norm. Each pass freezes all outward controls at their bounds
and solves again. A later rank loss reports the blocking bounds. Frozen
controls are reconsidered at the next accepted iterate. This local method
does not test bound multipliers or minimize total impulse.

Convergence requires every absolute scaled residual to be at most one
before checking the iteration limit. The line search halves the projected
step fraction from one through 2⁻¹⁹ and requires strict merit decrease.
It projects afresh for every fraction. A failed trial replaces the previous
failure reason. A non-improving valid trial retains it. The final report
distinguishes an infeasible trial, a stalled bound and lack of decrease.

The [external example](../examples/maneuver_targeting_consumer/README.md)
checks injection, refusals, bounds and mass against independent methods.
The [peer test](../packages/orbital_maneuver_design/test/injection_workers_test.exs)
compares ordered inputs, attempted points, successful counts, full results
and encoded plans after swapping two local VMs and losing one delivery.
Retry reruns only the missing solve from its inputs. No pending handle
crosses a VM or survives restart. Existing station-keeping checkpoints
remain between cycles. To roll back, restore the Elixir iteration, linear
solver and scaled Problem evaluation together and remove the compiler,
binding and Cargo registrations. Recheck plan digests and peer replay.

On an M1 Pro with OTP 29, seven warm J2 and drag raising solves gave
median impulse times of 73.97 ms before and 74.32 ms after the switch.
Finite raising measured 125.43 and 120.55 ms. Both used three successful
evaluations with two corrections. Propagation accounted for about 97%
and 98% respectively. These timings do not establish a speedup.

| Ground measurement on the same runtime | Elixir correction | Host correction |
| --- | ---: | ---: |
| Eight impulse solves, one task at a time, median of three | 586.50 ms | 585.08 ms |
| Same batch, four concurrent tasks | 166.15 ms | 153.54 ms |
| Ten-day LEO controller, median targeting time over three warm runs | 79.33 ms | 75.87 ms |
| Impulse solve, process growth range (eight samples) | 634,392–1,094,952 B (bimodal) | 634,392–1,100,920 B (bimodal) |
| Finite solve, median process growth | 1,798,688 B | 1,796,528 B |

Process growth compares BEAM process memory after a collection with the
sample immediately after solving. It includes retained heap capacity and
excludes native memory. The two raising cases made three targeting NIF
calls each. The injection needed seven, and each exhausted search needed
21. One call starts the solver after successful seed evaluation, then one
supplies each attempted trial, including errors. A refused seed makes no
targeting call.

The eight-case loopback replay used 14,439 B of inputs and 19,441 B of
outputs by external term size, including traced controls and plan bytes.
VM samples were 65.6 MB locally and 50.3–50.4 MB per peer. Sequential
requests took 123 ms on first placement and 54 ms after swapping, excluding
startup. These are VM samples and encoded sizes, not peak RSS or network
traffic. Timing includes tracing and first use.

A separate 3 × 3 probe used the raising Jacobian with nonzero test
residuals to force a correction. The earlier Elixir measurement used
the original seed residuals with the same shape. Median times were
2.34 µs for the old linear solve alone and 3.08 µs for the correction
including that solve. The native start and successful supply calls below
include conversion from prepared terms, scaling and the next request.
The columns are separate calls. The numbers are medians of seven warm
batch averages, with four warm-up batches discarded.

| Goals × controls | Start, µs | Supply, µs | Scheduler |
| --- | ---: | ---: | --- |
| 3 × 3 | 1.50 | 1.34 | Normal |
| 16 × 16 | 10.65 | 9.44 | Normal |
| 4096 × 16 | 2663 | 2611 | Dirty CPU |

Use the normal scheduler through 256 cells. At that cutoff the largest
observed batch average was 11.62 µs, well below 1 ms. Larger matrices
use dirty CPU scheduling since goal count is unbounded. These probes
do not bound worst-case latency over repeated active-set reductions.

The standalone release injection solve, including energy evaluation and
history but excluding independent checks, took 2.355 / 2.425 / 2.458 µs
per solve (minimum / median / maximum over 31 batches of 5,000 after
ten warm-up batches). Six accepted corrections give an amortized 0.404 µs
each including setup. Maximum resident set size was 1,949,696 B.
