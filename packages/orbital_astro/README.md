# orbital_astro

Namespace `Orbital.Astro`.

Mix builds Earth orientation, [drag evidence](../../docs/rust.md#prepared-drag-and-solar-pressure), [adaptive Cartesian propagation](../../examples/numerical_consumer/README.md)
and [prepared ephemeris batches](../../docs/rust.md#prepared-body-ephemerides)
with Rust 1.91 or later and the platform linker. The application loads all
four libraries at startup. The [surface force example](../../examples/surface_forces_consumer/README.md)
checks drag and pressure. The [dated replay](../../examples/propagation_replay_consumer/README.md)
exercises both inside the ordered Rust propagation path. Elixir retains
unsupported combinations and the independent scalar reference.
The [standalone example](../../examples/body_gravity_consumer/README.md)
also evaluates ordered Sun and Moon gravity at supplied stages.

Astrodynamics: environment and frame providers, force models, the propagator behaviours and registry, scenarios and the concurrent scenario runner, surface-site access geometry and spherical-scene helpers. Starts `Orbital.Astro.ScenarioSupervisor`.

See [Composable numerical propagation](docs/numerical_propagation.md) for ordered forces, integrators, packed fleet batches and checkpoints.

See [Analytic Moon](docs/analytic_moon.md) for opt-in lunar gravity, shadows, tides and pointing without a kernel.

For body-fixed acceleration and position gradients, see the
[standalone Rust example](../../examples/gravity_consumer/src/main.rs)
and the [optional ground backend](docs/numerical_propagation.md).
See [Tidal gravity](docs/tidal_gravity.md) for the optional solid Earth, ocean and pole corrections, input conventions and validation.

## Main modules

- `Orbital.Astro.Scenario`, `Orbital.Astro.ScenarioRunner`, `Orbital.Astro.ScenarioSupervisor`
- `Orbital.Astro.Propagator`, `Orbital.Astro.BatchPropagator` and the `Propagators.*` implementations (`TwoBody`, `J2`, `J2Drag`, ...)
- `Orbital.Astro.Environment`, `FrameTransform`, `ForceModels.*`
- `Orbital.Astro.AccessGeometry`, `SphericalScene`, `InputIntegrity`

## Distributed scenario recovery

With a nonempty `:task_supervisors` list, ScenarioRunner assigns chunks
round-robin and returns results in source index order. Each wave shares
one timeout after dispatch. A lost task affects every index in its chunk,
including any evaluations whose results had yet to leave the worker.
Other delivered chunks survive. A disconnected supervisor can fail again
on a later wave. The runner never redirects or retries work automatically.

Failure rows carry the coordinator node. The error is
`{:task_exit, {:nodedown, worker}}`, `{:task_exit, {:killed, worker}}` or
`{:task_exit, {:exited, worker, class}}`. The class is `:normal`,
`:shutdown` or `:other` to keep arbitrary task arguments out of reports.
Timeout rows use `{:task_timeout, milliseconds}`. Cancellation sends a
kill signal and discards late replies without waiting for a DOWN message.
A task may outlive the wave. Timeout alone proves neither that the work
stopped nor that a node was lost. Use the saved study report for explicit
failed-scenario retry on a surviving supervisor.

With a single named remote supervisor (`task_supervisor: {name, worker}`),
each task evaluates one scenario. The runner refills a slot when that task
exits, even if an earlier scenario is still running. Each task gets its own
timeout. On expiry the runner sends a kill signal and waits for the task
monitor's DOWN message. A reply received before DOWN wins. Otherwise a
timed-out task returns `{:task_exit, :timeout}`. The timeout does not bound
the supervisor's start call, which can block if a live supervisor stalls.

The same bounded task exit reasons above apply to this remote path.
Once a start call or task monitor reports disconnection, the runner marks
queued scenarios with `{:task_exit, {:nodedown, worker}}`, drains outstanding
tasks and retains delivered replies in original scenario order. A missing
supervisor on a live node and other launch errors still abort the call,
including during refill. Local, unsupervised, PID, global and via forms
continue to use task streams.

Studies rejects an unavailable node at admission with
`{:error, {:node_unavailable, worker}}`. After admission, a disconnect
can leave a remote task running across a partition. A restart under the
same node name before detection can also escape this check. Choose a
survivor explicitly with `Runner.retry_failed/3` and the saved source
report. Retrying may repeat remote work. A subset retry report counts
only that subset and cannot replace the full report for the original
manifest.

## Portable source verification

`InputIntegrity.verify_file/3` verifies the exact bytes before parsing. Its
success and failure evidence omits the local filename. A verified input is
identified by its consumer and SHA-256, alongside the table or snapshot ID
in the consuming product. A digest verifies content but does not authorize
opening a file.

`SourceBoundProvider.checked_in_options/0` resolves the campaign table under
the running application's `priv/environment/`. To use an authorized copy,
load it explicitly and pass the verified dataset to the provider.

```elixir
alias Orbital.Astro.Environment.SourceBoundProvider
opts = Keyword.put(SourceBoundProvider.checked_in_options(), :path, local_copy)
{:ok, dataset} = SourceBoundProvider.load(opts)
{:ok, config} = SourceBoundProvider.trusted_configuration(dataset: dataset)
```

Trusted file options must match the bundled configuration exactly. Moving
the bytes leaves the table identity and captured environment assumptions unchanged.

## Native trajectories

[State-only DOP853](docs/numerical_propagation.md#adaptive-integration-and-dense-output)
integrates eligible prepared environmental forces in one call. Ground callers
keep the same ordered force list, trajectory evidence and retry policy.
See the [standalone replay](../../examples/body_gravity_consumer/README.md)
for matched analytic and DE440s inputs.

`Orbital.Astro.Trajectory.prepare/4` accepts a cached UTC Earth scene, J2000
states or packed anchor rows, maximum spacing in seconds and a reconstruction
(`:zonal` by default or `:cubic`). See [trajectory providers](docs/numerical_propagation.md#trajectory-providers). It returns
`nil` for unsupported coverage or grids. The worker keeps one validated
environment and the last validated binary grid. The handle shares immutable
binaries across calls and is local to the VM. Preparation verifies the
strict order of Sun and anchor UTC seconds. Series preparation checks both
UTC and UTC plus TAI−UTC on the packed daily rows. Frame and access batches
reuse that proof. Trajectory preparation checks both daily keys again
when packing the environment. Its adapter reuses all three validated tables.
Only pass handles from preparation.

The [host Rust libraries](../../docs/rust.md#use-from-another-cargo-project)
share Earth orientation and J2 propagation with standalone programs.
See [orbit queries](../../docs/rust.md#orbit-queries) for typed coverage
and search errors. The adapters preserve scalar fallback, batch failure
reasons and the distinction between point mass and a zero J2 coefficient.
[Trajectory](../../crates/orbital_trajectory/src/lib.rs) implements the zonal and cubic timelines, terrestrial
transform, Sun interpolation, finite-disk geometry and contact search.
`native/trajectory_nif` decodes the [borrowed trajectory format](../orbital_mission_analysis/docs/mission_planning/numerical_batch_interface.md#trajectory-handle).
The platform and payload libraries link the same reader. Neither needs a
resource created by another native module.

The [host orbit interface](../../docs/rust.md#orbit-queries) exposes UTC
EME2000 positions and full inertial states independently of Sun and EOP
coverage. Check each query for gaps. Use `ground_report` only for the
terrestrial product. The trajectory adapter encodes its 128-byte suffix.
`native/orientation_wire` handles the shared timeline header and borrowed
daily and leap records for frames, access and trajectory batches. Cargo
callers supply typed slices directly. See the [external example](../../examples/ephemeris_consumer/src/main.rs).

## Earth orientation

`EarthOrientation` implements the CIO-based GCRF to ITRF chain using IAU 2006 precession,
IAU 2000A nutation adjusted for IAU 2006, observed celestial pole offsets, Earth rotation
angle and polar motion. A fixed parameter set supplies all six values at the state epoch.
`eci_j2000` denotes EME2000 and includes the fixed frame bias when transformed to ITRF.

```elixir
alias Orbital.Astro.{EarthOrientation, FrameTransform}
alias Orbital.Astro.EarthOrientation.{CIPTable, Parameters}
alias Orbital.Foundation.{CentralBody, Frame}

{:ok, eop} = Parameters.new(%{
  ut1_utc_s: -0.072073685, xp_arcsec: 0.0349282, yp_arcsec: 0.4833163,
  dx_mas: 0.1750, dy_mas: -0.2259, lod_s: 0.0
})
{:ok, result} = FrameTransform.transform(state, Frame.itrf(), CentralBody.earth(), eop)

{:ok, table} = CIPTable.build(start_tt_seconds, stop_tt_seconds)
{:ok, rotation} = EarthOrientation.rotation(state.epoch, eop, table)
{r, v} = EarthOrientation.state(rotation, state.position_km, state.velocity_km_s, :forward)
```

The lean example takes a GCRF state. Use `EarthOrientation.from_eme2000/1` before applying
the rotation to an EME2000 state. Use `:inverse` for the opposite direction, or use
`{:iers, eop, table}` as the facade's fourth argument to retain evidence. For the pure
GCRF ↔ EME2000 bias pass `:frame_bias`. State epochs retain their input scale.
TT drives precession and nutation. UT1 drives Earth rotation. Substituting TDB for TT
introduces a periodic time difference of up to about 1.7 ms. Substituting TT for UT1 in
recent decades introduces about 69 seconds, or roughly 32 km of equatorial rotation.

Access and visibility on Earth use the CIO chain with zero EOP when no source is configured.
For measured orientation, supply a local finals2000A snapshot with its SHA-256 identity.
Bulletin A includes forecasts. Bulletin B carries final observations and derives LOD from
the slope of UT1−TAI. Coverage ends at the last published sample for the selected bulletin.

```elixir
alias Orbital.Astro.EarthOrientation.{Series, Timeline}

{:ok, series} = Series.from_file(path, %{"sha256" => sha256},
  column_set: :bulletin_a, retrieved_on: retrieved_date)
{:ok, timeline} = Timeline.prepare(series, first_epoch, last_epoch,
  as_of: analysis_date, max_age_days: 7, predicted: :allow)
{:ok, result} = FrameTransform.transform(state, Frame.itrf(), CentralBody.earth(), timeline)
```

Interpolation uses four daily nodes with matching status, or a linear bracket at an edge or
status transition. Series-derived parameters carry continuous UT1−TAI through frame rotations,
including instants inside a leap second. Supply those instants on TAI via `Utc.to_tai/2`.
Span reports use fractional UTC days scaled to the actual day length. Fixed DUT1 parameters
require representable UTC counts.
`predicted: :reject` requires observed values in all groups, including LOD. A missing celestial
pole observation contributes zero offset and carries an absent status. The retrieval age check
uses the supplied calendar dates. The pinned leap-table expiry is recorded separately.

The default table interpolates nominal X, Y and s on a four-hour TT grid. In a 366-day
comparison the observed maximum component error was 3.4e-15 rad across 1,468 epochs.
The state transform differentiates all three rotations. In terrestrial axes it subtracts
`ω × position` from the rotated velocity. `ω` combines the full X, Y, s derivative, celestial
offset rates, ERA spin and polar motion including s′. Exact evaluation differentiates the
nutation and locator series in the same trigonometric pass. Prepared evaluation differentiates
the same six-point polynomial in one pass over each stencil. The daily
interpolant shares abscissae and column reads between values and slopes.
The two modes share a native matrix composition that reuses the angle functions
for the pole and spin rates. Use `Timeline.position_at/3` for geometry that needs no velocity.

For fixed instantaneous inputs, LOD sets spin. `Parameters.new/2` accepts a second map of
optional `xp_rad_s`, `yp_rad_s`, `dx_rad_s` and `dy_rad_s` rates, each zero by default.
Fixed and nominal inputs receive no extra tides. A daily series retains published or
derived `lod_s` for reporting. Its effective LOD in seconds is −86400 times the derivative
of corrected UT1−TAI, so spin follows the same UT1 as position. The daily interpolant
is continuous with one-sided derivatives. At a knot use the right interval, or the left
at the last sample. Observed-only rates use the left side if the next node is predicted
or absent and return `:unavailable_eop_rate` if neither side is observed. Linear intervals
use the secant. In the 2024 Bulletin A snapshot, maximum interior cubic derivative jumps
were 66.55 µs/day in UT1, 0.392 and 0.187 mas/day in xp and yp, and 0.097 and 0.118 mas/day
in dX and dY. The UT1 jump corresponds to 0.4 µm/s at 7000 km.

### Sub-daily Earth orientation

Daily finals2000A and C04 products default to `subdaily: [:ocean_tides, :polar_libration]`.
Choose the components at ingestion, for example `Series.parse(bytes, subdaily: [])` for
a simple-EOP comparison. Include `:ut1_libration` for the optional axial terms. Study
manifests and campaign orientation inputs use an array of the same names as strings.
The selection follows the series through UT1 inversion, timelines and native batches.
`Timeline.describe/1` reports the models. `Series.sample/3` also returns the actual deltas,
rates, effective LOD and derivative stencil. Direct queries evaluate at TT. Prepared timelines
interpolate half-hour TT samples. Table construction evaluates only values.
The lookup differentiates their interpolant, including at knots. Over 4001 epochs spaced 211 seconds apart starting at
765432100 TT seconds from J2000, all three components together differed from direct
evaluation by at most 0.0008 µas in either pole and 0.000041 µs in UT1. The largest
corresponding rate errors were below 8e-18 rad/s. Zonal tide removal is outside this model.

### Packed positions and rotations

Prepare a closed span once and reuse the timeline. The epoch binary contains
signed native-endian int64 pairs (floor seconds since J2000 and nonnegative
femtoseconds below 10¹⁵). All rows use the same scale. Positions are native-endian
float64 XYZ triples in km. Both directions between GCRF or EME2000 and ITRF
are supported. Matrix rows use the same passive convention as `FrameTransform.prepare/4`.

```elixir
alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform}
alias Orbital.Foundation.{Epoch, Frame}

first = Epoch.new!(0, :tai)
last = Epoch.add(first, 60)
{:ok, timeline} = Timeline.prepare(:nominal, first, last)
epochs = {:tai, <<0::signed-native-64, 0::signed-native-64, 60::signed-native-64, 0::signed-native-64>>}
points = :binary.copy(<<7000.0::float-native, 0.0::float-native, 0.0::float-native>>, 2)
{:ok, xyz} = FrameTransform.positions(points, epochs, Frame.gcrf(), Frame.itrf(), timeline)
{:ok, matrices} = FrameTransform.rotations(epochs, Frame.gcrf(), Frame.itrf(), timeline)
velocity = <<0.0::float-native, 7.55::float-native, 0.0::float-native>>
states = for <<p::binary-size(24) <- points>>, into: <<>>, do: p <> velocity
{:ok, fixed} = FrameTransform.states(states, epochs, Frame.gcrf(), Frame.itrf(), timeline)
```

The result owns a new binary of 24, 48 or 72 bytes per row (nine row-major
float64 values for a matrix). Inputs may be empty, repeated or unsorted.
Failure returns `{:error, {reason, zero_based_row}}` without partial output.
State rows contain XYZ km then XYZ km/s. They use the same arithmetic as
`prepare/4` and `apply/3`, including the target-axis velocity correction.
The evidence-bearing `transform/4` retains its tree composition order.
Use scalar preparation for exact series. The packed API requires
a prepared table. It uses the selected leap publication and preserves split
epochs at daily boundaries. UTC, TAI and TT have a native path. States also support geocentric TDB natively. Other scales (including GPS),
historical UTC, continuous fixed UT1−TAI parameters and exceptional chunks
use the scalar resolver. Work returns to the calling process between chunks
of at most 4096 rows. Up to 128 rows run on the normal scheduler, larger
chunks on a dirty CPU scheduler. At 128 fixed rows the respective calls took
10 and 20 µs on the benchmark host.

CIP and subdaily knots are anchored at integer multiples of their TT spacing
from J2000. The fractional argument is local to the absolute knot, so changing
the prepared span preserves overlapping results. This changes low bits relative
to grids anchored at the first query. The closed CIP span uses projected TT,
while daily coverage and prediction decisions retain split TAI. ERA, polar
motion and s′ are evaluated at each row following [IERS Conventions chapter 5](https://iers-conventions.obspm.fr/content/chapter5/icc5.pdf).

Run `ERL_FLAGS='+S 1:1' mix run dev/frame_batch.exs` here, appending `scalar`
for the scalar comparisons. Warmed medians of three runs on M1 Pro, OTP 29,
Elixir 1.20.4, in µs per position. Fixed uses zero parameters from TAI
second zero. Daily uses Bulletin A from MJD 60310 UTC with default subdaily
corrections. Both advance by 60 seconds. Scalar columns time preparation
and application before batching. Inclusive covers input packing, the packed
call and unpacking to tuples. Timeline construction is separate.

| Source | Rows | Scalar exact | Scalar prepared | Build | Pack | Packed | Inclusive |
|---|---:|---:|---:|---:|---:|---:|---:|
| Fixed | 1 | 29.99 | 2.08 | 186.50 | 0.176 | 0.505 | 0.711 |
| Fixed | 100 | 29.13 | 1.79 | 1.558 | 0.078 | 0.080 | 0.226 |
| Fixed | 4096 | 29.95 | 1.97 | 0.143 | 0.163 | 0.079 | 0.217 |
| Fixed | 525600 | 29.29 | 1.73 | 0.128 | 0.100 | 0.080 | 0.304 |
| Daily | 1 | 45.05 | 3.31 | 329.69 | 0.181 | 0.545 | 0.767 |
| Daily | 100 | 43.58 | 2.92 | 2.646 | 0.081 | 0.151 | 0.298 |
| Daily | 4096 | 42.78 | 3.05 | 0.505 | 0.094 | 0.170 | 0.322 |
| Daily | 525600 | 43.03 | 3.12 | 0.458 | 0.119 | 0.198 | 0.396 |

Run `mix run dev/frame_accuracy.exs` to check both grids. On both 525600-row grids every GCRF to ITRF matrix matched scalar prepared
evaluation byte for byte. The following measured maxima compare interpolation
to exact CIP with identical EOP at each epoch. They describe these samples only.
The matrix column is the largest absolute element difference.

| TT grid | X, Y or s (rad) | Derivative (rad/s) | Matrix | Angular velocity component (rad/s) |
|---|---:|---:|---:|---:|
| 1 hour | 3.57e-16 | 9.88e-20 | 3.57e-16 | 9.38e-20 |
| 4 hours | 3.68e-15 | 8.42e-19 | 3.68e-15 | 8.40e-19 |

### Orientation performance and reproducibility

Run `ERL_FLAGS='+S 1:1' mix run dev/kinematic_bench.exs` here. These are
medians of five warmed runs on an M1 Pro with OTP 29 and Elixir 1.20.4.
The benchmark uses 2,000 UTC epochs spaced 431.97 s apart from MJD 60401
in the 2024 Bulletin A excerpt, default corrections and a four-hour CIP table.
Exact rotation uses the first day's fixed parameters at every fourth query.
Times include native calls and result construction.

| Operation | Position only (µs) | With rates (µs) |
|---|---:|---:|
| Prepared timeline rotation | 2.357 | 2.552 |
| Prepared rotation and application | 2.535 | 3.111 |
| Exact rotation | 25.388 | 29.394 |

Before grid anchoring and packed caches, ten days of tables took 6.29 ms to build and occupied 50,400 bytes, excluding
the source series and shared coefficient literals. Against the previous scalar
evaluation, all position matrices and knots matched bit for bit on this host.
Prepared angular velocity, polar motion, celestial offset and UT1 rates were
unchanged. The largest absolute differences for exact angular velocity
(x, y, z) were (1.62e-27, 2.59e-26, 0) rad/s. The corresponding X, Y, s
derivative differences were at most (1.62e-27, 4.04e-28, 3.95e-31) rad/s.
These are measured differences, not bounds on the physical model.

For downstream comparisons use the same scheduler flag. From
`packages/orbital_estimation` run `mix run ../orbital_bench/dev/station_motion.exs`
with and without the `fit` argument, then
`mix run ../orbital_bench/dev/station_estimation.exs measured`. From
`packages/orbital_astro`, build `native/gravity_field/build`, set `COST_G`
to the [comparison inputs](docs/tidal_gravity.md#one-day-orbit-effect) and run
`mix run ../orbital_bench/dev/tidal_gravity.exs --orientation` for degree 70,
300 samples and a 1,200 s arc. Station loading and gravity retain their
distinct IERS argument conventions.

### Terrestrial rate contributions

The following speed scales are radius times peak angular rate, in mm/s. They bound each
contribution separately for the sampled epochs. The sweep used the 366 daily Bulletin A
rows in `test/fixtures/earth_orientation/observed_2024.txt` at 03, 09, 15 and 21 UTC
within each complete day. Spin change compares daily UT1 slope with interpolated LOD
before adding the default sub-daily terms.

| Contribution | 7000 km | 42164 km |
| --- | ---: | ---: |
| Celestial pole and CIO | 0.05492 | 0.33081 |
| Celestial pole offsets | 0.0000962 | 0.000580 |
| Daily polar motion | 0.001444 | 0.008699 |
| Sub-daily polar motion | 0.002837 | 0.01709 |
| Daily spin change | 0.000375 | 0.002257 |
| Sub-daily UT1 | 0.003002 | 0.01809 |
| TIO locator s′ | 5.05e-10 | 3.04e-9 |

The sub-daily implementation derives from IERS Conventions Center software.
See the [derivation and attribution](priv/earth_orientation/IERS.md) and
[software licence](priv/earth_orientation/IERS_CONVENTIONS_LICENSE).

ERFA coefficient rows in `priv/earth_orientation` are compiled offline. To regenerate from a local
ERFA v2.0.1 checkout, run `python3 dev/extract_earth_orientation.py /path/to/erfa/src`.
The extractor checks the source hashes. The ERFA notice accompanies the rows. Run
`mix run dev/earth_orientation_bench.exs` in this package to repeat the accuracy sweep and timings.
[ERFA v2.0.1](https://github.com/liberfa/erfa/tree/v2.0.1), [SOFA Earth attitude cookbook](https://www.iausofa.org/cookbooks).

## Lunar and barycentric frames

Use `FrameTransform.transform/3` with a context for geometric states. Prepare
the data once for a span and reuse it across epochs. For example, this
converts a Moon-centred spacecraft to mean Earth axes, then to the
Earth–Moon barycentric rotating frame.

```elixir
alias Orbital.Foundation.{Epoch, Frame, StateVector}
alias Orbital.Astro.FrameTransform
alias Orbital.Astro.FrameTransform.Context
alias Orbital.Astro.Environment.{Ephemeris, LunarOrientation, CR3BP}

epoch = Epoch.new!(820_500_000, :tdb)
span = {epoch, Epoch.add(epoch, 86_400)}
s = StateVector.new!({1900, 0, 0}, {0, 0, 1.6}, epoch, Frame.moon_icrf())
{:ok, lunar} = LunarOrientation.prepare(:bundled, span)
{:ok, fixed} = FrameTransform.transform(s, Frame.moon_me(), %Context{lunar: lunar})

{:ok, kernel} = Ephemeris.load("de440s.bsp")
pairs = [moon: :earth, moon: :earth_moon_barycenter]
{:ok, ctx} = Context.prepare(kernel, pairs, span, lunar: lunar)
{:ok, rotating} = FrameTransform.transform(fixed.state, Frame.earth_moon_rotating(), ctx)
{r, v} = CR3BP.to_normalized(%CR3BP{}, rotating.state)
```

Each centre pair works in either direction. Declare the direct pairs needed
between Earth, Moon, Earth–Moon barycentre, Sun and solar-system barycentre.
The SPK reader cancels common ancestors. ICRF axes at these centres are
geometric translations of GCRF axes, without light time, aberration or
relativistic coordinate scaling. EME2000 axes at Earth, Moon and the
Earth–Moon barycentre include the fixed bias. Pass `earth: timeline` for
ITRF or TEME. SPK and lunar angles use TDB. The geocentric TT conversion
has about 9.3 µs maximum measured error, about 1 cm at lunar orbital speed.
Use TDB input to avoid that conversion. For the full series pass
`time_options: [tdb_model: :fairhead_bretagnon]` to `Ephemeris.prepare/5`
and `EphemerisProvider.fetch/2`, or `tdb_model: :fairhead_bretagnon` directly
to `Ephemeris.at/3`. Window and query options are independent. Convert
observer-dependent endpoints separately before preparing a window, since
each needs its own UT1 fraction. Prepared provenance describes the window
conversion and provider result provenance describes the query conversion.
SPK interpolation still uses binary64 TDB seconds.

Select `Frame.moon_pa()` for DE440 principal axes, `Frame.moon_me()` for
mean Earth, or `Frame.iau_moon()` for the explicit lower-accuracy model
that needs no kernel. See [orientation data and accuracy](priv/lunar/README.md).
Use a path and `expect_sha256:` instead of `:bundled` for a longer PCK span.
For a lunar station, pass `central_body: CentralBody.moon()` and
`site_orientation: {Frame.moon_me(), ctx}` to `AccessWindows.detect/2`
or `Products.access/2`. The site longitude is east-positive in the selected
axes on a sphere of radius 1737.4 km. Lunar terrain and refraction are omitted.

The synodic x axis points from Earth to Moon and z follows their relative
angular momentum. The velocity transform includes the orbital plane's
motion from differentiated SPK velocity. Include the Moon–Earth pair for
these axes even if the origin stays fixed. Pass `:earth` or `:moon` to
`Frame.earth_moon_rotating/1` to move the origin. Only barycentric states
can be converted to dimensionless coordinates. Length and time units are
constant, independent of instantaneous separation. To study the circular
limit, pass a `%CR3BP{}` system in place of the kernel. A real ephemeris
does not conserve the circular model's Jacobi constant.

[Independent verification](test/fixtures/cislunar/README.md) covers
orientation, centre shifts, rotating axes, propagation and site geometry.

### Caller-supplied TT−TDB

For a numerically integrated geocentric correction, prepare a combined or
standalone time SPK once and reuse it. The library does no network I/O.

```elixir
alias Orbital.Astro.Environment.{Ephemeris, TimeEphemeris}
alias Orbital.Foundation.Epoch

{:ok, kernel} = Ephemeris.load(path, expect_sha256: digest, label: "DE440t")
window = {Epoch.new!(0, :tdb), Epoch.new!(86_400, :tdb)}
{:ok, model} = TimeEphemeris.prepare(kernel, window)
{:ok, {seconds, rate}} = TimeEphemeris.value_and_rate(model, 3600)
{:ok, tdb} = Epoch.convert(Epoch.new!(3600, :tt), :tdb, tdb_model: model)
```

Both endpoints are inclusive. Direct queries take TDB seconds past J2000.
`value/2` returns the offset alone and `batch/2` returns one value and rate
result per input. TT→TDB uses two fixed-point evaluations within the mapped
window. Coverage errors propagate without falling back to the default.
Pass `time_options: [tdb_model: model]` for each ephemeris window or query
that needs this conversion. Evidence includes `tdb_model` and `tdb_source`
with file and prepared digests, selected descriptors, window and units.

Following the [coordinate time SPK convention](https://arxiv.org/abs/1507.04291)
and [JPL time kernel notes](https://ssd.jpl.nasa.gov/ftp/eph/planets/bsp/README.txt),
the reader selects X of target 1000000001 or 1000000003 relative to 1000000000,
frame 1. Type 2 differentiates X and type 3 reads Vx in s/s. TCB arguments,
TCG−TCB alone and native non-DAF files are unsupported. Use Fairhead–Bretagnon
with a site and UT1 fraction for the topocentric term.

Preparation compares the offset and rate against the full geocentric series
at each selected piece's ends and midpoint. The rate uses a centred ±100 s
difference. Limits of 50 µs and 1e-12 s/s allow over 150 times the measured
DE440t maxima (247 ns and 6.59e-15 s/s). These samples check sign and units.
Pin the file digest to verify identity.

Daily absolute maximum and RMS differences from DE440t, in seconds, using
401,793 samples overall and 73,050 within one Julian century of J2000:

| Span | Fairhead–Bretagnon max | RMS | Circular 179 max | RMS |
| --- | ---: | ---: | ---: | ---: |
| 1550–2650 | 2.467e-7 | 1.436e-7 | 9.956e-6 | 2.640e-6 |
| 1900–2100 | 5.894e-8 | 2.928e-8 | 9.260e-6 | 2.717e-6 |

The series agreed with PyERFA to 7.92e-16 s across the full span.
Against jplephem the largest errors across the daily grid and six-hour
excerpt grid were 2.17e-19 s and 1.04e-25 s/s. Regression tolerances are
5e-19 s and 3e-25 s/s. See the [verification excerpt and reproduction steps](test/fixtures/time_ephemeris/README.md).
Run `DE440T_KERNEL=/path/de440t.bsp mix run dev/time_ephemeris_bench.exs`
to measure preparation and evaluation locally.

## Equinox, orbit-relative and station frames

Use `FrameTransform.prepare(source, target, epoch, policy)` to reuse a rotation across
states at one epoch. `FrameTransform.apply(rotation, position_km, velocity_km_s)`
returns the transformed pair. The `:model_only` policy connects GCRF, EME2000, nominal
IAU 2006 MOD and nominal IAU 2006/2000A TOD. Their orientations depend on TT.
An EOP policy also connects ITRF and TEME. The latter uses GMST82 and polar motion
without the TIO locator, following Vallado's Rev 2 convention for SGP4 interchange.
MOD and TOD remain quasi-inertial. The direct TEME to ITRF edge retains Vallado's
frozen-pole convention. Its ERA spin uses the corrected UT1 slope for series or
supplied LOD for fixed parameters. Kinematic TEME to celestial velocities include
CIO tilt through ITRF. They omit the equinox precession term in the GMST82
derivative, about 7.09e-12 rad/s at J2000 (50 µm/s at 7000 km and 0.30 mm/s
at 42164 km).
[Vallado et al., Appendix C](https://celestrak.org/publications/AIAA/2006-6753/AIAA-2006-6753-Rev2.pdf)

### FK5 interchange

`Frame.mod_fk5()`, `Frame.tod_fk5()` and `Frame.gtod_fk5()` distinguish IAU 1976
mean of date, IAU 1980 true of date and Greenwich true of date (PEF) from
modern axes. Following the SANA frame registry, CCSDS MOD and TOD select
the first two by default and TDR selects the third. For nominal celestial
transforms, `:model_only` applies precession and nutation to GCRS axes
without bias. EME2000 retains its separate IAU 2006 bias.

```elixir
{:ok, series} = Series.parse(bytes, format: :finals1980, column_set: :bulletin_a)
{:ok, timeline} = Timeline.preflight(series, first, last, [])
policy = {:fk5, timeline, :published_iau1980}
{:ok, rotation} = FrameTransform.prepare(Frame.itrf(), Frame.tod_fk5(), epoch, policy)
```

The direct policy accepts a timeline or fixed parameters. It connects GCRF,
EME2000 and the three FK5 frames to ITRF through polar motion without s′.
Use `:none` in place of `:published_iau1980` for a nominal reduction. Published
offsets enter nutation and the longitude offset also enters the equation of
the equinoxes as δψ cos ε̄. The IERS 1996 complementary terms begin at
1997-02-27 00:00 UTC. ERFA eqeq94 always includes them and Vallado switches
on 1997-01-01. Velocities include precession, nutation, offset slopes, the
GMST82 derivative scaled by the UT1 rate, equinox motion and polar motion.

[USNO finals](https://maia.usno.navy.mil/ser7/readme.finals) supplies IAU 1980
dψ/dε in mas. [finals2000A](https://maia.usno.navy.mil/ser7/readme.finals2000A)
uses those columns for dX/dY. A geometric conversion would miss differences
in frame bias, precession and nutation between the models. Supply both pairs
in fixed parameters when comparing corrected reductions. Missing dψ/dε
on a required edge returns `{:missing_frame_data, :fk5_pole_offsets}`.

The ordinary IERS policy keeps the CIO path to ITRF and TEME. Crossing from
FK5 through that path records `:fk5_cio_closure`. For Vallado Example 3-15,
the two reductions of the same terrestrial position to GCRF differ by
8.32 mm with published corrections and 914.35 mm with nominal FK5 against
the corrected CIO result. Use the direct policy to reproduce legacy reductions.
See `dev/fk5_reference.py` for the independent ERFA and Vallado comparisons.

`LocalOrbitalFrame.prepare(chief, axes, :rotating, acceleration_km_s2)` constructs
RTN/RIC, CCSDS LVLH (Z nadir), VNC or TNW axes. Use `:inertial` to freeze the axes
at the chief epoch. `LocalOrbitalFrame.relative(frame, deputy)` returns displacement
and relative velocity in those axes. [CCSDS orbit-relative frames](https://sanaregistry.org/r/orbit_relative_reference_frames/)

`Topocentric.prepare(site, body)` constructs an east-north-up station frame using the body’s reference ellipsoid. Earth sites use WGS-84 geodetic latitude and ellipsoidal height in kilometers. Convert catalogue heights measured above mean sea level before use. Custom bodies without a reference ellipsoid use their declared radius as a sphere.
`Topocentric.enu/2` and `sez/2` project a body-fixed position relative to the station.
`look_angles/3` takes body-fixed position and velocity and returns geometric range in km,
azimuth east of north, elevation in degrees, and their rates per second. Azimuth and
both angular rates are undefined at zenith and nadir.

## Tracking station motion

`Orbital.Astro.StationMotion` evaluates sparse pairs of reference sites and epochs.
It returns ITRF displacement in metres, velocity in metres per second and the prepared
ITRF-to-inertial transform. The input coordinates are **tide-free ITRF kilometres**.
The caller supplies the Earth orientation timeline, kernel and loading data.

```elixir
alias Orbital.Astro.{StationMotion, Environment.Ephemeris}
alias StationMotion.{BLQ, Site}

{:ok, blocks} = BLQ.parse(File.read!(blq_path))
site = Site.new!("A", position_km,
  reference_epoch: reference_epoch, velocity_m_year: {0.012, -0.021, 0.003},
  blq: Map.fetch!(blocks, "A"))
{:ok, kernel} = Ephemeris.load(kernel_path)
{:ok, sun} = Ephemeris.prepare(kernel, :sun, :earth, {first, last})
{:ok, moon} = Ephemeris.prepare(kernel, :moon, :earth, {first, last})
motion = %{models: [:plate, :solid, :ocean, :pole], sun: sun, moon: moon}
requests = Enum.map(epochs, &{site, &1})
results = StationMotion.evaluate(motion, requests, %{frame_policy: timeline})
```

Each entry is `{:ok, sample}` or `{:error, reason}` in request order. For long arcs,
`StationMotion.stream/3` reads lazily and shares work across consecutive requests at
the same epoch. The eager API groups even nonadjacent requests. Set `:frame` to
GCRF (default) or EME2000 and supply `:time_options` for the chosen epoch conversions.
Cover all observation endpoints with both the timeline and the kernel.

| Model | Convention and required inputs |
| --- | --- |
| `:plate` | Constant Cartesian metres per Julian year and a tagged reference epoch. Elapsed time is measured in TT. |
| `:solid` | IERS 2010 Chapter 7 degrees 2 and 3, out-of-phase and latitude terms, 31 diurnal and five long-period corrections. No permanent-tide subtraction. Supply geocentric SPK or prepared analytic states including velocity. A centred one-second stencil advances the rotated body states linearly. |
| `:ocean` | BLQ up, west and south amplitudes in metres and Greenwich lags in degrees. The geodetic axes stay fixed. Interpolate complex admittance at J2000 frequencies for 342 constituents, then differentiate the epoch phases analytically. |
| `:pole` | Measured IERS series with polar motion and slopes, geocentric axes and the [2018 secular pole](https://ilrs.gsfc.nasa.gov/docs/2018/ILRS_ASC_EGU2018_PRESENTATIONS.pdf#page=129). Nominal orientation is rejected. |

BLQ keys are uppercase. The six rows use M2, S2, N2, K2, K1, O1, P1, Q1, Mf, Mm and Ssa.
Use a file with `$$ CMC: YES` for a centre-of-mass orbit. The parser records
`:yes`, `:no` or `:unknown` without converting the coefficients. Errors include
the one-based line, field and reason. Omit disabled models and their inputs.

`Orbital.Astro.Tides.Arguments.at/3` accepts a convention and TT and UT1 seconds
since J2000. The Chapter 6 `:conventional` form uses GMST06 + π and the frame
model's Delaunay angles. The `:step2` form computes τ before adding lunar
precession, shifting K1 by about 0.13° in 2009. The `:tdfrph` form uses UT1
day fraction minus lunar elongation. At the HARDISP example its τ exceeds the
conventional value by 23.6 arcseconds with TT−UT1 of 66.184 seconds.

The published P1 radial out-of-phase coefficient is −0.07 mm. Orekit uses
+0.07 mm. DEHANTTIDEINEL case D duplicates case C's output for different
inputs, so the tests use A–C and [independent displacement vectors](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_station_motion/README.md).
See the [source and licence notes](priv/earth_orientation/IERS.md#station-displacements).

The portable backend is the default. For the optional harmonic kernel run
`native/ocean_loading/build` from this package, call
`Orbital.Astro.StationMotion.Native.load("native/ocean_loading/target/release/liborbital_ocean_loading")`
and add `backend: :native` to the motion map. The library path omits the suffix.

## Workspace dependencies

`orbital_assurance`, `orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Astro.ArtifactCatalog`, the contract modules this package owns.
- Provides `:model_validation_providers`: `Orbital.Astro.Propagators.ValidationRecords`.
- Consumes `:propagator_backends`: backend descriptors (`name`, `module`, `validation_id`, ...) read by `Orbital.Astro.Propagators.Registry`.

## Tests

```sh
tools/gate orbital_astro
cd packages/orbital_astro && mix test
```

An Earth-orientation `Series` carries the dataset descriptor for the exact
finals2000A bytes its parser consumed. Campaign orientation identifies the
archived records used to build its timeline. The campaign table descriptor
also names the upstream sources and their response hashes.

## Offline reference-data ingestion

`Orbital.Astro.ReferenceData.ingest(format, bytes, source: source)` returns
`{:ok, %Ingested{dataset: descriptor, value: value, report: report}}` or an error.
`ingest_file(format, path, %{"sha256" => digest}, opts)` verifies the exact bytes before parsing.
Supply `retrieved_at: datetime` for a caller-reported instant or `retrieved_on: date` for day precision.
Applications own retrieval. For a local example, run
`{:ok, snapshot} = Orbital.Astro.ReferenceData.bundled(:earth_orientation)` and inspect
`snapshot.report["segments"]["ut1"]`. The bundle also contains `:leap_seconds`.
Other kinds return `{:error, :not_bundled}`. C04 has no official short snapshot and space-weather
redistribution involves multiple data providers.

| Format | Typed value and selection |
|---|---|
| `:finals2000a` | EarthOrientation.Series, Bulletin A (default) or `column_set: :bulletin_b`. |
| `:eop_c04` | EarthOrientation.Series, daily 0h IAU 2000 dX/dY EOP 20 C04. Use `Series.node_sigmas/2` for published errors. The file is validated across its full span. Building a series requires two usable samples from 1972 onward. |
| `:leap_second_dat`, `:leap_seconds_list` | Foundation.LeapSecondTable. The NTP list requires its published SHA-1 line. |
| `:celestrak_sw_csv` | ReferenceData.SpaceWeather. `lookup(series, date)` returns the published fields and flux and geomagnetic quality. The forecast boundary for geomagnetic data uses the caller's retrieval instant. |

A parsed leap publication is available for inspection even if it contains a
negative step. For conversion, call `ReferenceData.pin_leap_seconds(snapshot, expected_sha256)`.
Pass the returned handle as `leap_seconds: handle` to `Series.parse/2`,
`Series.from_file/3` or EOP ingestion. Queries, sampled parameters and rotations
retain that choice. A daily UT1−TAI jump over 0.5 s raises a table mismatch
error in either EOP format. This check only covers adjacent usable records.

The report uses UTC modified Julian days. Each coverage interval and quantity segment has
`first_mjd`, `last_mjd`, `bounds` and `cadence`. Closed intervals include both endpoints,
half-open intervals exclude the last endpoint, and a node covers its exact epoch.
The ingestion report lists each formal error's unit, published counts by status and closed
unpublished MJD runs. `Series.node_sigmas(series, mjd)` reads packed daily errors on demand.
The [finals2000A](https://maia.usno.navy.mil/ser7/readme.finals2000A) and
[finals](https://maia.usno.navy.mil/ser7/readme.finals) Bulletin A columns supply observed
and predicted errors. Blank fields and all Bulletin B errors return `nil`. Polar motion uses
arcseconds, UT1 and LOD seconds, and dX/dY or dψ/dε milliarcseconds. C04 also retains polar
rate errors in arcseconds/day. `Series.uncertainty_at/2` accepts an epoch and
`Series.uncertainty/2` accepts closed pairs of TAI seconds since J2000. Both apply the
[study aggregation rule](../orbital_studies/README.md#formal-error-limits). Transform
queries never decode the error table.

EOP quality segments describe published nodes. C04 reports its full validated file span separately from usable coverage. Its historical paired
zero celestial-pole placeholders before 1984 are classified as absent. Daily weather samples cover UTC days and monthly forecasts cover
discrete nodes. The report lists gaps at that transition. Leap coverage ends at the declared expiry.
To ingest another format, pass a module implementing `Orbital.Astro.ReferenceData.Format`,
returning the typed value and the same coverage and segment fields.

## Downlink pass geometry

Prepare one Earth-orientation timeline for the entire analysis span. Pass it to
access detection as `earth_orientation: timeline` and reuse it for every
spacecraft and station when building pass capacities.

```elixir
{:ok, timeline} = Timeline.prepare(eop_series, first_epoch, last_epoch)
site = Topocentric.prepare(station, CentralBody.earth())
geometry = Orbital.Attitude.PassGeometry.oriented_sampler(site, state_at, timeline, :nadir_fixed, :tracking)
```

Here `state_at.(t)` returns an inertial spacecraft state at contact time `t`.
Its epoch and frame determine the transform. Each query applies the EOP series
at that epoch and interpolates nominal celestial pole coordinates and CIO locator
from the shared four-hour table. Out-of-span queries and rejected EOP predictions
raise an error. For replay, include the orbit identity, EOP dataset identity,
prediction policy and CIP method, step and grid origin in `geometry_source.state`.
For an ephemeris with its own transforms, `PassGeometry.sampler/5` accepts a
callback returning `{state, prepared_transform}`.

The sampler computes range, geometric elevation and the transmit-to-receive unit
direction in ITRF. Each antenna frame is an ordered triple of unit axes in ITRF.

Spacecraft `:nadir_fixed` uses CCSDS LVLH (+X transverse, +Y opposite the
orbit normal, +Z toward Earth). With `:station_tracking`, +Z points to the
station and +X lies along the projected orbit normal. A parallel roll reference
raises an error. Alternatively, supply a function returning an active
body-to-inertial Hamilton quaternion at each time. Ground `:enu_fixed` uses
east, north and up. Ground `:tracking` uses +Z toward the spacecraft and a
horizontal +X along increasing azimuth, with station east at the zenith keyhole.
Optional `:spacecraft` and `:ground` mount quaternions map parent-frame coordinates
into antenna coordinates, matching `Orbital.Link.Antenna.Mount.prepare/1`. Both default to identity.
Near zenith the azimuth can change rapidly. For linear or elliptical feeds, choose
a time step that resolves the roll swing.

The four-hour table's largest measured X, Y or s interpolation error over the
year-long validation sample was 3.33e-15 rad. An estimated rotation perturbation
of 1e-14 rad corresponds to about 70 nm at a radius of 7000 km and about
8e-12 degrees of elevation at 500 km range. Across 601 one-second samples on the
reference pass, the largest terrestrial position and elevation differences
from exact evaluation were 0.53 nm and 3.55e-14 degrees. Crossing sensitivity
also depends on the local slope at the threshold.

Run the physical comparison from `packages/orbital_bench` with
`ERL_FLAGS='+S 1:1' mix run dev/pass_capacity.exs --physical`.
On an Apple M1 Pro (OTP 29, one scheduler, median of five warmed runs), one day of
table preparation took 0.853 ms. With the same finals2000A series, a GCRF-to-ITRF
transform took about 32 µs with exact CIP and 3.1 µs with the table.

| 600 s physical pass | Grid step | Geometry evaluations | Exact CIP | Prepared table |
|---|---:|---:|---:|---:|
| S-band, nadir-fixed | 10 s | 145 | 5.91 ms | 1.57 ms |
| X-band, station-tracking | 10 s | 201 | 7.93 ms | 2.11 ms |
| S-band, nadir-fixed | 1 s | 661 | 26.52 ms | 7.71 ms |
| X-band, station-tracking | 1 s | 701 | 28.41 ms | 7.56 ms |
| S-band, nadir-fixed | 0.05 s | 12037 | 485.76 ms | 136.65 ms |
| X-band, station-tracking | 0.05 s | 12061 | 489.77 ms | 141.74 ms |

Both paths selected the same clock, crossings and supported bits at every step.

In the one-day synthetic fleet (24 spacecraft, four planes, five stations),
the detector found 521 contacts with identical acquisition and loss times.
Capacity on those same windows took 1.054 s with exact CIP and 0.425 s with the
table. Median/p95 capacity time per contact fell from 1.68/2.95 ms to
0.62/1.81 ms. Access detection took 0.997 s and 0.189 s respectively.
Including table preparation once, access plus capacity took 2.051 s and
0.615 s. Every contact retained its clock, segment crossings and bit count.
The largest dwell-bin change was 5.85e-12 s and the largest margin change
was 8.53e-14 dB.
