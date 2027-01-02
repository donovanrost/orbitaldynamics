# Ardatz frame and kinematics study

[Ardatz](../rust.md#dated-moving-frames) implements the mixed approach with checked quaternions. The original matrix study follows.

**Recommendation for review.** Give Rust callers typed source and
destination frames for known transformations. Keep runtime identifiers
for individual stations, vehicles and instruments. Check exact time and
the prepared context on every boundary. Use a fully dynamic representation
when loading a frame graph. Resolve a path once before processing a batch.

An imaging payload illustrates the split. The compiler can tell whether
a transform starts in payload or body axes. The two instruments on a bus
can both use payload axes. The selected instrument, its mounting revision
and the time of the attitude estimate still matter.

## What a caller writes

The [experimental interface](experiments/frames/lib.rs) separates a frame's
origin and axes. A transform is read left to right in application order.

```rust
let site_to_space = site_to_fixed.then(fixed_to_inertial)?;
let station_state = site_to_space.state(local_state)?;
let recovered = site_to_space.inverse()?.state(station_state)?;

let camera_to_space = camera_to_body.then(body_to_inertial)?;
let look = camera_to_space.vector(boresight)?;
let aperture = camera_to_space.state(sensor_origin)?;
```

The sensor origin has a velocity even when the sensor is rigidly mounted.
The boresight only rotates. A point receives an origin offset, a
displacement receives rotation alone, and a free vector is a distinct
input to the same rotation arithmetic. A state carries both a point and
its coordinate derivative. No operation implicitly normalizes a vector.

| Representation | Example | What the caller gains and must supply |
| --- | --- | --- |
| Static | `Frame<ThisStation, Itrf>` | Zero-size markers distinguish even specific stations. New identities need new types or dispatch. Best for a closed configuration. |
| Runtime | `Frame<Origin, Axes>` | One concrete type fits a heterogeneous registry. A reversed path compiles. Check the origin and axes at binding, composition and use. |
| Mixed | `Frame<Station, Itrf>` with `Station(7)` | A terrestrial station cannot fill the Earth-centred slot. Stations share a type. Compare their keys at runtime. |

The mixed approach is the proposed SDK default. Keep the same checks
when a dynamic path is bound to a typed destination. Numeric identifiers
in this experiment stand for keys in one immutable context. For production,
resolve them against the recorded graph, model revisions and time data.
A worker-local index cannot establish identity across processes.

## Convention shared by both callers

Write M for the source-to-target coordinate matrix, ω for angular velocity
in target axes, and p and u for the source origin's position and coordinate
velocity in target axes. With km, km/s and rad/s the forward equations are

```text
q  = M r
r' = q + p
v' = M v − ω × q + u
```

The cross product uses q. Using the translated point would also transport
the moving origin already accounted for by u. The inverse first removes
p and u, adds ω × q to the velocity and rotates back with Mᵀ. For two
edges, apply the second state transform to the first origin. Rotate the
first rate into the final axes before adding the second rate. The test
also composes two nonzero, nonparallel rates.

This follows [Prepared](../../packages/orbital_astro/lib/orbital/astro/frame_transform/prepared.ex)
and extends the coincident-origin operation in
[Orientation](../../crates/orbital_orientation/src/state.rs). The
[trajectory domain](../../crates/orbital_trajectory/src/ephemeris.rs)
already checks frame and clock at runtime. Retain its original split
query and provider coverage checks. The experiment uses a resolved TAI
femtosecond count and a context revision as the common stamp. Keep the
original label, scale and conversion evidence described in
[Denbora](chronology.md) with the prepared context.

[Foundation Rotation](../../crates/orbital_foundation_rotation/src/lib.rs)
uses active scalar-first Hamilton quaternions. [Slew](../../crates/orbital_attitude_slew/src/rotation.rs)
takes a body-to-payload mount. To express a payload ray in inertial axes,
apply the conjugate mount and then the body attitude. The rotated basis
vectors form the columns of M. For a body spinning with positive spatial
rate in inertial axes, this body-to-inertial path uses its **negative**
as ω in the equation above. A body-axis gyro reading must first be
expressed in the proper axes.

## Independent evidence

The [two fixtures](experiments/frames/fixtures.rs) share a TT noon epoch
on 2000-01-01, or −32.184 s from noon TAI. They are synthetic tests of
conventions, with no claim about a real vehicle or measured orientation.

- **Station.** Start at [6378, 0, 0] km in terrestrial axes with a
  1 m/s eastward drift. Use the actual trajectory clock and host Earth
  state preparation with a zero pole grid, fixed UT1 equal to UTC and
  TAI − UTC of 32 s. Compose translation into ITRF with the inverse
  Earth rotation into GCRF. The independent position function uses the
  [Earth rotation angle](https://github.com/liberfa/erfa/blob/master/src/era00.c)
  as a linear function of UT1 in this simplified case. It omits the
  tiny time derivative of the terrestrial origin locator at TT noon.
- **Sensor.** Use a [2, 1, 3] m lever arm, a +90° body-to-payload mount
  about x, and a +90° body attitude about inertial z. The requested
  payload +Z direction is inertial −X. The vehicle translates at
  [0, 7.5, 0.2] km/s and rotates at 0.03 rad/s about z. The independent
  position function adds an explicitly rotated lever arm to the linear
  vehicle path. The aperture velocity was [−0.00006, 7.49997, 0.2] km/s.

The [host checks](experiments/frames/main.rs) differentiate these position
functions at ±1 s and ±0.5 s and use Richardson extrapolation. They do
not call the candidate matrix, cross product or inverse to generate the
reference. Both compilers and all three representations produced the
same reported residuals.

| Largest component error relative to the position derivative | Station | Sensor |
| --- | ---: | ---: |
| Complete transform, km/s | 4.334 × 10⁻¹² | 1.517 × 10⁻¹³ |
| Frame motion omitted, km/s | 0.4578 | 0.000060 |

The derivative regression limit is 10⁻¹⁰ km/s. Forward composition,
inverse recovery and sequential application also agreed on nonzero local
states within 10⁻¹⁰ km and 10⁻¹¹ km/s per component. The
[ground comparison](experiments/frames/ground.exs) independently built the
paths using Prepared and checked all six forward and inverse states plus
the quaternion boresight. The existing [orientation rate checks](../../packages/orbital_astro/test/orbital/astro/earth_orientation_rates_test.exs)
and [pass geometry tests](../../packages/orbital_attitude/test/pass_geometry_test.exs)
exercise the unchanged ground callers.

## Which failures are visible?

The [external compiler probes](experiments/frames/probes.sh) passed eight
valid calls per compiler and rejected all eight substitutions with Rust
type mismatches. These included a wrong origin with the same axes, reversed
state and sensor paths, reversed composition in both chains, exchanging
points and displacements, and treating a state as a free vector. Diagnostics
identified the expected and supplied types, for example Itrf versus Gcrf.
A fully dynamic path instead reports which identity disagreed at runtime.

| Runtime error | Exercised condition |
| --- | --- |
| `Origin` | Wrong source origin, wrong station key, or mounting edge joined to another vehicle |
| `Axes` | Reversed runtime transform or incorrect destination axes |
| `Epoch` | A different row, state or second edge just one femtosecond away |
| `Context` | Same physical instant with another preparation revision |
| `Rotation` | Reflection. The prototype also checks unit rows, mutual orthogonality and determinant +1 to 10⁻¹¹. |
| `NonFinite` | Nonfinite rate. The transform also checks finite offsets, coefficients and results. |

Two fault controls explain why independent verification must remain.
Reversing the spin sign still passed a round trip with its own inverse.
The derivative check detected the error. A transposed rotation with a
matching header passed binding and orthogonality checks. The station
position was wrong by over 1000 km in at least one component. Validate
the decoded row against the requested origin, axes, instant and revision,
then preserve source evidence and independent physical checks. A declared
label alone cannot authenticate the numbers.

## Host cost

The [benchmark](experiments/frames/benchmark.rs) links each caller and
representation separately. Each cell gives Rust 1.91 followed by 1.100
on Apple Silicon. Rates are median nanoseconds per transformed item
over nine samples of 8192 batches of 256 inputs. Linked text is the
Mach-O executable's entire `__text` section in bytes, including setup
and reporting. Timings exclude preparation, composition and I/O.

| Caller and keys | ns per item | Linked text bytes | Transform / input bytes |
| --- | ---: | ---: | ---: |
| Station state, plain arrays | 5.94 / 5.92 | 255628 / 255592 | 144 / 48 |
| Station state, static | 9.72 / 9.01 | 258312 / 257640 | 176 / 80 |
| Station state, mixed | 9.79 / 9.15 | 258388 / 257448 | 192 / 96 |
| Station state, runtime | 10.22 / 9.29 | 258108 / 257640 | 192 / 96 |
| Sensor vector, plain arrays | 2.68 / 2.21 | 242828 / 242664 | 72 / 24 |
| Sensor vector, static | 7.99 / 8.45 | 245848 / 245096 | 176 / 64 |
| Sensor vector, mixed | 8.14 / 8.72 | 245932 / 244840 | 192 / 64 |
| Sensor vector, runtime | 7.08 / 7.82 | 245736 / 244904 | 192 / 64 |

The plain paths use existing prepared arithmetic without per-item metadata
or output checks. The checked paths return dated values. All checked sensor
variants carry a full state transform even for a ray. The measurements
include these layout differences. Sample ranges overlapped substantially.
Choose the interface for its error coverage. For dense workloads, evaluate
validating one homogeneous batch header, keeping a rotation-only path
for vectors and retaining packed inner loops.

The [earlier frame and matrix review](../rust_foundations.md#frames-and-units)
keeps runtime bindings, packed evidence and estimator factors with their
current owners. This comparison supports testing typed edges in downstream
Rust callers. It provides no reason to replace local covariance kernels,
select a matrix dependency or add scalar NIFs. OTP retains preparation
workflows, supervision, distribution, identity and recovery. Removing the
experiment leaves existing adapters and published data intact.

## Reproduce

From the repository root with rustup, Rust 1.91.0 and 1.100.0, and the
Thumb target installed on 1.100.0, run the [offline driver](experiments/frames/run.sh).

```sh
sh docs/architecture/experiments/frames/run.sh
```

For the ground witness, prepare both test profiles and run the same driver
with the optional comparison.

```sh
tools/test --only-changed --jobs 1 orbital_astro -- \
  test/orbital/astro/earth_orientation_rates_test.exs \
  test/orbital/astro/kinematic_orientation_test.exs \
  test/orbital/astro/frame_transform_test.exs test/orbital/astro/frame_batch_test.exs
tools/test --only-changed --jobs 1 orbital_attitude -- \
  test/pass_geometry_test.exs test/slew_test.exs
sh docs/architecture/experiments/frames/run.sh --ground
```

The temporary [Cargo project](experiments/frames/manifest.toml) uses only
workspace library paths. The portable library and its vector dependency
type-checked for `thumbv7em-none-eabihf`. Host preparation stays separate.
Device linkage, runtime, stack, large fleet specialization and distributed
candidate replay remain unmeasured. Exercise real provider identity and
coverage with a dated orbit before selecting a public library boundary.
