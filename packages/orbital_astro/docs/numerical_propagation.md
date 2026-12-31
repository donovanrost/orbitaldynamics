# Composable numerical propagation

The four scalar presets use the same Cartesian integration engine. Select a
preset for its established validation envelope and trajectory evidence. To
supply an ordered force list directly, call the numerical propagator.

```elixir
alias Orbital.Astro.ForceModels.AtmosphericDrag
alias Orbital.Astro.Propagators.Numerical
alias Numerical.{Gravity, Packed, RK4}

forces = [{Gravity, [degree: 2, order: 0]}, {AtmosphericDrag, []}]
integrator = {RK4, [max_step_s: 10.0]}
{:ok, trajectory} = Numerical.propagate(scenario, forces, integrator)
```

Gravity includes the central attraction. Degree zero gives point-mass gravity.
Degree two, order zero includes the J2 perturbation and assumes the inertial
z axis is the body pole. Each contribution returns acceleration in km/s².
The engine adds the vectors in configuration order. A force module implements
`Orbital.Astro.ForceModels.Force`. Its preparation callback receives the
configuration and scenario template once per configuration row. Supply immutable
environment inputs there. Each evaluation receives absolute seconds since J2000
on the declared time scale, Cartesian position and velocity, and an optional
stage environment containing any shared Sun positions and body orientations. Return a vector or a typed error. Describe
the prepared assumptions and estimable parameters separately for evidence.

RK4 supports fixed steps and adaptive step doubling. Steps restart at each
output and impulsive burn. A replacement integrator implements
`Numerical.Integrator` and returns its controller state after each interval. A free-running dense integrator implements
`Numerical.Stepper`. It initializes an opaque cursor, advances to cover each
elapsed output offset and supplies interpolation inside its accepted steps.

## Empirical atmospheric drag

NRLMSISE-00 models the neutral atmosphere from the surface upward. NRL fitted data up to about 1,000 km geodetic altitude. Above that height, density follows the model’s own extrapolation. Supply a local CelesTrak SW-All CSV or constant indices. The library reads caller-supplied data offline. Prepare one immutable weather table for all spacecraft using that dataset.

```elixir
alias Orbital.Astro.{Environment.NRLMSISE00, ReferenceData}
alias Orbital.Astro.ReferenceData.MsisWeather

{:ok, input} = ReferenceData.ingest(:celestrak_sw_csv, File.read!(path), source: "CelesTrak")
{:ok, weather} = MsisWeather.prepare(input)
provider = {NRLMSISE00, [weather: weather, body_frame: {:iers, timeline}]}
forces = [{Numerical.Gravity, [degree: 2]}, {AtmosphericDrag, [atmosphere_provider: provider]}]
{:ok, trajectory} = Numerical.propagate(scenario, forces, {Numerical.DOP853, []})
```

For constant indices use `MsisWeather.constant(previous_flux, centered_flux, ap)`. Flux uses observed Earth-distance F10.7 in solar flux units. The first flux comes from the preceding UTC day and the centered 81-day flux from the current day. Daily Ap selects the daily model. A seven-element Ap tuple selects storm mode. The tuple contains the daily average, four successive three-hour values from the current slot back to nine hours earlier, and two eight-slot means ending 12 and 36 hours earlier. Supply 57 hours of history. Lags follow UTC calendar slots, which can differ from an elapsed-seconds lag across a leap second. On continuous clocks, 23:59:60 retains the final weather slot of the UTC day. The IERS orientation provider currently returns an error within that second because its UTC scalar cannot represent it. Uniform rotation supports stages within the leap second.

Observed and interpolated daily rows use storm mode. Daily predictions use daily Ap. Monthly predictions interpolate published fields between nodes. A missing Ap value produces a typed error. The archived SW-All snapshot has 45 daily predictions followed by monthly flux predictions without Ap. Its usable empirical interval ends at the last daily node. Missing input fails space-weather preflight by default. Predicted and unclassified inputs produce warnings by default. Recent observed geomagnetic values may still be provisional. Exact-byte file and prepared-table digests bind the inputs. Study manifests accept `nrlmsise00` with either `constant_indices` or a `space_weather` object containing a path and SHA-256. A retrieval timestamp supplies the reference date for geomagnetic quality assessment.

Constant weather evidence uses the `nrlmsise00.constant_indices.v1` convention and records `f107` (previous day) and `f107a` (centred 81-day mean) in solar flux units, with `ap` as a daily value or a seven-element storm list in input order. All three fields use floating-point numbers.

Drag uses GTD7D mass density in kg/m³, including anomalous oxygen. Apparent local solar time comes from the terrestrial spacecraft and Sun longitudes, with noon assigned on the exact pole. Air co-rotates around the instantaneous frozen pole. The initial air velocities on the two archived arcs differed from Orekit’s full transform by 7.1 to 8.8 × 10⁻⁸ relative. This omits winds, length-of-day changes and pole rate. The default integrator policy splits at UTC three-hour boundaries and evaluates the final stage of the old segment with its old inputs.

The position Jacobian differences density on three terrestrial axes with a 1 m half-step. The thermal and species mixing predicates use the nominal height throughout a stencil. NRL's cutoffs make density discontinuous at some altitudes. The local Jacobian describes the selected branch. A trajectory crossing such a surface can also have a sensitivity to the crossing time that the variational integrator omits.

Against the Orekit one-day 400 km storm arc, the drag-induced position rows of the STM had a relative Frobenius error of 0.00000326 with the full gradient and 0.00196 with a vertical-only gradient. On a 250 × 450 km orbit the 5 s flow differences gave residuals of 0.0000170 and 0.0000151, with a refinement difference of 0.0000316. This bounds a crossing-time contribution only to roughly 0.0001 of the drag-induced position rows on that orbit. The 20 s and 5 s state endpoints differed by 1.70 cm after one day.

The implementation follows the US-government NRL Fortran distribution and the February 2002 coefficients. JB2008 awaits permission to translate the SET software or an independently sourced formulation. [NRL source](https://map.nrl.navy.mil/map/pub/nrl/NRLMSIS/NRLMSISE-00/NRLMSISE-00.FOR) · [Picone et al.](https://doi.org/10.1029/2002JA009430)

Build the optional first-party Rust drag kernel with `native/msis/build` from
`orbital_astro`. Load it once with
`NRLMSISE00.Native.load("native/msis/target/release/liborbital_msis")` and
set `backend: :native` in the empirical provider options. Elixir is the
default. Both kernels compile the same NRL coefficient table.

## Third-body gravity

Prepare geometric positions over the entire propagation span, then share the returned
handles across fleet configurations. Use the same ephemeris release for positions and
third-body gravitational parameters. For DE440 the NAIF constants are in km³/s².
[NAIF DE440 constants](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/pck/gm_de440.tpc)

```elixir
alias Orbital.Astro.Environment.Ephemeris
alias Orbital.Astro.ForceModels.ThirdBody
alias Orbital.Astro.Propagators.Numerical
alias Orbital.Foundation.Epoch

{:ok, kernel} = Ephemeris.load(kernel_path)
start = scenario.initial_state.epoch
window = {start, Epoch.add(start, scenario.duration_s)}
options = [axes: :eci_j2000, outputs: :position]
{:ok, sun} = Ephemeris.prepare(kernel, :sun, :earth, window, options)
{:ok, moon} = Ephemeris.prepare(kernel, :moon, :earth, window, options)

bodies = [{sun, 132712440041.27942, "NAIF gm_de440.tpc BODY10_GM"},
          {moon, 4902.8001184575496, "NAIF gm_de440.tpc BODY301_GM"}]
forces = [{Numerical.Gravity, [degree: 2]}, {ThirdBody, bodies}]
{:ok, result} = Numerical.propagate_variational(scenario, forces, {Numerical.DOP853, []}, [])
```

The force uses the geometric difference between the gravitational fields at spacecraft
and central body. Battin's rationalized difference limits cancellation when the two
fields have similar magnitudes. At a close encounter the direct difference is
well-conditioned. The position Jacobian is the tidal tensor at the spacecraft and
the velocity Jacobian is zero. The model omits relativistic corrections, aberration
and light time. TDB-compatible DE coordinates and GMs are used directly with the
Newtonian equations. The SPK reader applies the ICRF-to-EME2000 bias during preparation.

Stage times use the declared scale. TAI and UTC are converted to TDB using the geocentric
TT–TDB series. A UTC interval crossing a leap second requires a continuous integration
scale such as TAI. Requests outside prepared coverage return an error. The force description
records body order, GM, source, axes and position identities for checkpoint validation.

For a dataless Earth-centred Sun, use `%Orbital.Astro.Environment.AnalyticSun{}` as the
position handle. In a 30-day GEO arc with the same DE440 Moon this substitution changed
the final position by 8.45 m. The eclipse detector defaults to this analytic Sun and
accepts `sun_direction_provider: {Orbital.Astro.Environment.EphemerisProvider, [prepared: sun]}`
for a kernel-backed geometric Sun.

For lunar gravity or shadow without a kernel, use
`Orbital.Astro.Environment.AnalyticMoon.prepare(window, outputs: :position)`.
See [analytic Moon accuracy and coverage](analytic_moon.md). The analytic
columns below use prepared records for both bodies where selected.

Warm single-scheduler M1 Pro medians from
[`third_body.exs`](../../orbital_bench/dev/third_body.exs) are in microseconds
per state-only RHS evaluation. Each sampled the same prepared one-year window.

| Central field | Off | SPK Sun | SPK Moon | SPK both | Analytic Moon | Analytic both |
|---|---:|---:|---:|---:|---:|---:|
| Point mass | 0.12 | 1.52 | 1.01 | 2.36 | 0.88 | 1.63 |
| J2 | 0.18 | 1.61 | 1.08 | 2.44 | 0.95 | 1.70 |
| 70×70 Elixir | 85.51 | 86.52 | 86.19 | 87.08 | 85.70 | 86.80 |
| 70×70 Rust | 6.83 | 8.66 | 8.09 | 9.42 | 7.99 | 8.78 |

A one-hour J2 run with 252 DOP853 stage evaluations took 0.162 ms without
third bodies and 0.827 ms with both. With the STM the corresponding times
were 1.19 and 2.02 ms. For one day and 4,728 stages, state-only times were
2.64 and 14.97 ms, and STM times were 21.39 and 37.01 ms. A packed batch of
1,024 sixty-second arcs took 44.4 and 200.2 ms including result packing.
Preparing the two one-year tables took 3.15 ms. Preparing and binding 64
configurations took 0.75 ms with shared handles and 223 ms when rebuilt for
each row. Hashing the compact force binding took 1.74 µs.

The analytic Sun covers 1950-01-01 through 2100-01-01 TDB. The force checks
the complete arc against the selected model or prepared table bounds at preparation
and again for a displaced fleet item. Individual queries also enforce coverage.

Seven-run single-scheduler Apple M1 medians for eclipse search on retained
trajectories are shown below. The LEO study contains two one-hour scenarios
at 60-second output cadence. The refresh uses its accepted state and a
600-second horizon at 10-second cadence. The SPK Sun used DE440s at J2000.
[Benchmark script](../../orbital_bench/dev/eclipse_sun.exs)

| Eclipse search | Explicit vector | Analytic Sun | SPK Sun |
|---|---:|---:|---:|
| LEO access study (2 windows) | 1.72 ms | 2.16 ms | 4.19 ms |
| Candidate refresh (0 windows) | 0.70 ms | 0.94 ms | 1.87 ms |

Evaluating the precession matrix at every query took 2.79 µs per solar
position, and the two analytic searches took 3.42 and 1.41 ms. Interpolating
annual ecliptic basis vectors reduced the position cost to 0.24 µs. The
built-in analytic geometry path also avoids computing the shadow margin twice
during a root evaluation.

## Adaptive integration and dense output

For state-only `Numerical.propagate` and `propagate_at`, Mix builds a
[host solver](../../../docs/rust.md#adaptive-cartesian-arcs) for floating
Cartesian inputs. [Ordered forces](../../../docs/rust.md#prepared-environmental-arcs)
can include point mass or degree two order zero, constant-rate exponential
drag, prepared third bodies and one cannonball pressure model with Earth as
the only occulter. Time-dependent forces require J2000 TDB and geometric
Earth-centred EME2000 `Ephemeris` handles. Use up to 16 distinct sources.
For a shared Sun, pass the same prepared handle to third-body gravity and
pressure. The solver locates pressure contacts unless disabled.
The ground API prepares the model, elapsed grid and explicit contact stops
once. One dirty CPU call integrates the arc. Queries on the returned
`DenseEphemeris` use a bounded native lookup. Use `DenseEphemeris.step_count/1`
for the number of retained polynomials. Storage is private to the producer.

The scalar implementation handles integer state components, grids above
65,536 uniform outputs, zero-only grids, inputs outside native numeric
ranges, unprepared or custom providers, other timed scales, empirical drag,
multiple switches, gravity fields, callbacks, breaks, maneuvers,
variational and fleet calls. This preserves the existing impulse, provider
and checkpoint policies. A native failure is returned directly.
Accepted step extrema retain the numeric type of the selected input bound.
The original settings remain in trajectory assumptions.

Select `{Numerical.DOP853, options}` for Dormand–Prince 8(5,3). Its internal
steps end at the trajectory end, impulses, and finite-burn boundaries. A seventh-order continuous
extension supplies samples inside accepted steps. Every attempted step uses
the same ordered forces. The controller weights each Cartesian component by
its absolute tolerance plus `rel * max(abs(start), abs(end))`, and combines
the embedded fifth- and third-order estimates over all six components.

| Option | Default | Meaning |
| --- | ---: | --- |
| `abs_position_km` | 1e-6 | Absolute tolerance per position component in km |
| `abs_velocity_km_s` | 1e-9 | Absolute tolerance per velocity component in km/s |
| `rel` | 1e-12 | Relative tolerance per component |
| `min_step_s` | 1e-6 | Smallest retry step in seconds. A shorter final step can land on a hard boundary. |
| `max_step_s` | 300 | Largest proposed step in seconds |
| `initial_step_s` | nil | First proposal. The default estimates it from the initial state, derivative and a trial Euler step. |
| `max_steps` | 1,000,000 | Total accepted plus rejected attempts across shards |
| `retain_steps` | 0 | Maximum accepted polynomials to retain for subsequent queries. Zero disables retention. |

For short arcs with a known force time scale, `initial_step_s` can reduce the
number of small startup steps. A proposal within one percent of a hard stop
lands on it, which avoids a short final step. Fleet calls accept zero retention
and keep only the polynomial required for continuation.

Local tolerances control a single step. Over 100 unperturbed orbits with a
7,000 km semimajor axis, the default final position errors were 2.45 m at
eccentricity zero, 40.1 m at 0.1 and 237 m at 0.7. The benchmark's tight setting
gave 0.40 mm, 2.62 mm and 28.7 mm respectively. Earth-intersecting eccentric
orbits here are mathematical point-mass tests.

For event searches, give the ephemeris a retained-step budget. With zero
retention, dense output still supplies ordinary output samples.

```elixir
{:ok, trajectory} =
  Numerical.propagate(scenario, forces, {Numerical.DOP853, [retain_steps: 4096]})

ephemeris = trajectory.assumptions.dense_ephemeris
{:ok, state} = Numerical.DenseEphemeris.at(ephemeris, query_epoch)
source = Orbital.Events.EventSearch.Source.from_dense!(ephemeris)
```

The access and eclipse products select this source when the trajectory carries
an ephemeris. Detector adapters also accept `interpolation: :dop853`.
Queries outside coverage return `{:unknown, :outside_state_source_coverage}`.
A query exactly at an impulse returns the post-burn state. A search run that
crosses a jump returns `{:error, :discontinuous_state_source}`. Search a
continuous coast on either side. The search cadence bounds the time between
checks. Two crossings inside one check interval or a tangent root can escape
detection.

The controller records accepted and rejected counts, smallest and largest
accepted steps, and RHS calls for initialization, integration and dense output.
Exhausting the attempted-step or retention budget returns `:max_steps_exceeded`
or `:retained_step_limit`. Failure to satisfy tolerance at the minimum step
or advance the epoch returns `:step_size_underflow`. The checkpoint holds the
last accepted integration node, endpoint derivative, next proposal, statistics
and the polynomial covering the output boundary. Continuation starts from
that integration node, even when the last emitted state was interpolated.

The tableau and continuous extension follow [Hairer’s DOP853 implementation](https://www.unige.ch/~hairer/software.html).

## Indexed batches and continuation

```elixir
descriptor = Numerical.descriptor(scenario)
row = %{scenario: scenario, forces: forces, integrator: integrator}
work = [{0, 0, 0, 2}]
{:ok, [{:ok, first}]} =
  Numerical.propagate_many(descriptor, [row], [scenario.initial_state], work)

{:ok, [{:ok, next}]} =
  Numerical.propagate_many(descriptor, [row], [scenario.initial_state],
    [{0, 0, 2, 1}], checkpoints: %{0 => first.checkpoint})
```

A work item selects a state, a configuration, the first output sample index,
and an output count. All indices start at zero. The configuration template
supplies the spacecraft, central body, maneuvers, duration and output cadence.
The indexed state supplies the actual starting position, velocity and epoch.
Absolute burn epochs must fall within that trajectory. The descriptor binds
the central body and origin, J2000-axis frame, epoch scale, units and layout
version. A caller transforms states into this frame and scale before packing.

A call accepts at most 8,192 states, 4,096 configurations, 4,096 work items
and a total of 65,536 requested output epochs. Work indices, table sizes and
the output budget are checked before integrating. Results retain work order,
including duplicates. A failed trajectory returns `{:error, reason, checkpoint}`.
The checkpoint is nil until the first successful output. The successful prefix
can be requested again. Treat checkpoints as opaque. Pass the original state,
configuration and descriptor when continuing at the next sample index. The
checkpoint retains the absolute epoch, elapsed time on the original mesh,
remaining burns and controller statistics. Sharding at an output boundary
reproduces the complete run bit for bit, including the fractional last sample.

The Elixir runner executes sequentially. The caller owns the immutable input
and output and can cancel between bounded calls. The default selection is `outputs: [:state]`, with a nil STM field.

## Scheduled maneuvers

Pass an ordered list in `Scenario.new!/4` with `maneuvers:`. For example:

```elixir
alias Orbital.Foundation.Maneuver.{FiniteBurn, ImpulsiveBurn}

trim = ImpulsiveBurn.new!(:trim, epoch, {0.0, 0.005, 0.0}, :rtn, isp_s: 300)
raise = FiniteBurn.new!(:raise, later_epoch, 120, 10, 300, {1, 0, 0}, :vnc)
```

Finite burn arguments are ID, ignition epoch, duration (s), thrust (N), specific
impulse (s), raw direction vector and axes. An impulse supplies km/s and an
optional specific impulse. The axes are inertial, RTN (RIC), VNC, TNW or CCSDS
LVLH. Local impulses use the pre-burn state. Continuous thrust follows the local
axes at every stage. Resolve coincident events by ending the active burn, applying
impulses in list order, then starting the next burn. Finite burns may contain
impulses. Two simultaneous finite thrust windows return an error.

The spacecraft supplies wet and dry mass. Constant flow gives exact linear mass
during thrust. An impulse with specific impulse uses the rocket equation.
Drag and solar pressure use the resulting mass on thrust and coast segments.
The returned maneuver rows give boundary masses, propellant used and equivalent
delta-v. For an impulse inside a finite burn, the finite row counts only its own
continuous thrust. For absolute time queries, call `ManeuverPlan.compile(scenario)`
in the propagators namespace and `ManeuverPlan.mass_at(plan, query_epoch)`.
State-dependent thrust would require a coupled mass equation.

Use `{:maneuver, id, name}` in the parameter list. An impulse supports
`:dv_1`, `:dv_2`, `:dv_3` and `:epoch`. A finite burn supports `:thrust`,
`:start`, `:duration`, and `:dir_1` through `:dir_3`. Start shifts both ends.
Direction derivatives act on the supplied vector before normalization, giving
a rank-two block. The mass sensitivities continue through subsequent coasts
and burns. Independent timing derivatives at coincident boundaries return a
typed error. At an impulse, `DenseEphemeris.at(ephemeris, t, :left)` and
`:right` select the one-sided state. The same argument selects STM limits.

For indexed fleet work pass `plans: [%{maneuvers: burns, wet_mass_kg: wet,
dry_mass_kg: dry}]` and `plan_indices:` with one zero-based index per work row.
The checkpoint binds the selected plan and mass. Both adapters use the same
16-byte work record. To set an impulsive execution prior, place the covariance
returned by `Orbital.Astro.StateCovariance.ManeuverPrior.gates/5` on the
three delta-v component selectors, in order. These count toward the existing
16-parameter limit. The fixed magnitude and pointing terms are one-sigma velocity
components in km/s. Proportional magnitude is a dimensionless fraction of the
commanded speed increment. Proportional pointing is a small angle in radians,
giving a one-sigma velocity of |Δv| times that angle on each of two independent
transverse axes. [Gates, JPL Technical Report 32-504 (1963)](https://ntrs.nasa.gov/citations/19640003365)

## State transition matrix and parameter sensitivities

```elixir
forces = [{Numerical.Gravity, [degree: 2]}, {AtmosphericDrag, []}]
parameters = [{:force, 1, :drag_coefficient}]
{:ok, result} = Numerical.propagate_variational(scenario, forces,
  {Numerical.DOP853, [retain_steps: 1024]}, parameters: parameters)
{:ok, matrix} = Numerical.DenseEphemeris.stm_at(result.trajectory.assumptions.dense_ephemeris,
  Orbital.Foundation.Epoch.add(scenario.initial_state.epoch, 15))
```

Each entry of `result.stm` is a flat row-major list with six rows and `6+p` columns, at the corresponding
trajectory epoch. The first six columns differentiate the current Cartesian state with respect to its
initial state. Both axes use x, y, z, vx, vy, vz in the descriptor frame. The four position/velocity
blocks have units 1, s, 1/s and 1 respectively. Additional columns follow the ordered parameter selectors.
Their units are km and km/s per parameter unit. Drag coefficient is dimensionless. Selectors identify
the zero-based contribution index and the parameter name in its description.

The initial matrix is [I | 0]. Fixed and adaptive RK4 and DOP853 advance each column on the same
stages as the state. The top three derivatives are the velocity perturbation. The bottom three are
the two acceleration Jacobians applied to position and velocity perturbations, plus the selected
force parameter derivative. Adaptive control measures state error. Thus each column differentiates
the numerical map on the accepted mesh. Long arcs and high eccentricity can require tighter state
tolerances for the desired matrix accuracy. For ten revolutions at a semimajor axis of 7000 km,
the maximum block-normalized errors against the analytic Kepler flow were 1.36e-9, 4.10e-8 and
1.52e-6 at eccentricities 0, 0.1 and 0.7 with default DOP853 tolerances. Fixed 5 s RK4 yielded
1.59e-9, 2.22e-9 and 8.14e-5. Tight DOP853 yielded 2.03e-13, 1.97e-13 and 1.43e-10.
The eccentric case exercises the mathematical point-mass model. DOP853 also integrates columns on the continuous-extension
stages. A scheduled, state-independent inertial velocity increment has an identity state Jacobian.
Local-axis impulses also transform the inherited columns through the derivative of the pre-burn frame rotation. Dense queries default to the right limit.

Force modules may implement `partials(prepared, t, r, v, env, parameter_names)`, returning
`{acceleration, da_dr, da_dv, da_dp}` or a tagged error. Each 3×3 Jacobian is a flat row-major tuple.
A position-only contribution can return nil for `da_dv`. Supply one acceleration vector per selected
parameter, in request order. The optional `prepare_partials/2` receives the derivative policy and
returns `{:ok, prepared, method}` or an error before integration. The drag provider's optional
`density_slope(product)` returns kg/m³ per km. The exponential provider differentiates its captured
density analytically. For third-party forces or density providers, `partials: :central_difference`
enables a symmetric state or altitude difference with step `6e-6 * max(1, abs(component))` in the
descriptor units. A general force costs twelve perturbation evaluations plus the nominal evaluation,
a position-only force costs six plus nominal, and a missing density slope costs two density queries.
Estimable parameters require an explicit derivative. The scalar trajectory assumptions and each
successful fleet item list the methods in contribution order.

To request fleet matrices, pass `outputs: [:state, :stm]` and set `parameters` and `partials` on
each configuration as needed. Each successful item contains `stm` and `parameters`. Checkpoints bind
the output mode and selectors and preserve the original initial-state epoch across shards. Each
configuration accepts up to 16 selectors. The supplemental matrix budget is 2,400,000 elements for
all requested samples, including failed rows. Invalid selector layouts fail the call before integration.
A well-formed but unavailable parameter fails the affected item.

## Packed layout version 2

```elixir
{:ok, states, jobs} = Packed.encode(descriptor, [scenario.initial_state], work)
{:ok, result} = Packed.propagate_many(descriptor, [row], states, jobs)
```

| Buffer | Big-endian fields in storage order |
| --- | --- |
| Input or output state | 64 bytes. Signed i64 whole J2000 seconds, unsigned u64 femtoseconds below 10¹⁵, then six IEEE 754 f64 values for x/y/z in km and vx/vy/vz in km/s. |
| Work | Four u32 values. State index, configuration index, first sample index and sample count. |
| Output status | One byte per work item. One indicates valid states, zero indicates a failure. |

Output states are contiguous in work order, then increasing sample index.
A failed item occupies its requested number of zero-filled rows. Ignore those
rows and read the indexed reason and checkpoint. Configuration rows and the
checkpoint side table remain Elixir terms. Output buffers use the caller's
descriptor. The same Elixir runner computes both layouts, so binary64 inputs
require exact equality for scalar, term and packed states. External-reference
comparisons use the tolerance of the corresponding force-model envelope.

The optional packed `stm` field is a map with `version: 1`, a `data` binary and an `items` list
in work order. Each entry declares `columns`, `parameters` and derivative provenance in `partials`.
Consume `count * 6 * columns * 8` bytes per item. Each sample stores the combined matrix in row-major,
big-endian binary64 order. Failed items occupy the same number of zero-filled bytes as valid items.

## Static spherical-harmonic gravity

`GravityField` includes central attraction and the requested harmonic terms.
Use it as the gravity contribution in a force list. It supplies an analytic
Cartesian position Jacobian for scalar and fleet STM propagation. Load the
coefficients and prepare the immutable derivative tables once for configurations
and continuation shards that share a field.

```elixir
alias Orbital.Astro.EarthOrientation.Timeline
alias Orbital.Astro.ForceModels.GravityField
alias GravityField.Coefficients

{:ok, source} = Coefficients.load(path, degree: 70, order: 70)
{:ok, field} = GravityField.prepare_field(source, outputs: :both)
{:ok, timeline} = Timeline.prepare(eop_series, first_epoch, last_epoch)
forces = [{GravityField, [field: field, body_frame: {:iers, timeline}]}]
{:ok, trajectory} = Numerical.propagate(scenario, forces, {Numerical.DOP853, []})
```

ICGEM static `gfc` records supply fully normalized coefficients, the reference
radius in metres and GM in m³/s². The loader converts these to km and km³/s².
Both the monopole and perturbation use the file's GM. Headerless NGA EGM96 and
EGM2008 files require `format: :nga`, `modelname:`, `mu_km3_s2:`, `radius_km:`
and `tide_system:`. For either format, `order` defaults to the requested
`degree`, bounded at 360. File loading streams through the original bytes,
including discarded degrees, for the SHA-256. `Coefficients.parse/2` accepts
bytes with the same options. A wholly omitted first degree represents a
geocentric origin. NGA also permits an implicit unit monopole. Missing
coefficients elsewhere in the retained triangle produce an error.

For state-only configurations use `outputs: :acceleration`. For STM-only
configurations use `outputs: :partials`. The default `:both` supports either
request. Pass `backend: :native` at field preparation to pack the tables once.
Passing loaded coefficients directly as `field:` builds the required tables
for that call. Checkpoints bind a digest of the retained coefficient values,
including edits made before field preparation.

Force evidence records the source hash, format, model, degree and order,
physical constants, normalization, tide system, backend and orientation.
The static loader preserves the declared tide system and rejects time-variable
records and unnormalized data. Set the optional [tidal gravity](tidal_gravity.md)
configuration to add solid Earth, ocean and pole corrections with analytic partials.

An IERS timeline maps EME2000 positions to terrestrial axes at each stage. Its
coverage must include every item's integration span. The force transforms the
acceleration and Jacobian back to EME2000. Zonal terms therefore follow the
modeled Earth pole, including precession, nutation and polar motion. For a
prescribed rotation about the integration-frame z axis, use
`{:uniform_rotation, epoch, angle_rad, rate_rad_s}` on the scenario's time
scale. The angle is the passive celestial-to-body rotation at that epoch.
The closed-form J2 preset uses an integration-frame pole.

The [host Rust evaluator](../../../docs/rust.md#use-from-another-cargo-project)
can prepare static fields from normalized pairs. The optional native backend
borrows the Elixir-prepared table for each body-fixed evaluation. Packed
degrees through 122 use the normal scheduler. Larger tables use a dirty
CPU scheduler. Differentiation raises degree and order by one for
acceleration and two for partials.

Elixir is the default. To select the optional native CPU backend, run
`native/gravity_field/build` from this package with Rust 1.91 or later.
Load the resulting library once per VM, then set `backend: :native` in the
force options. Normal builds and default tests use Elixir.

```elixir
:ok = GravityField.Native.load("native/gravity_field/target/release/liborbital_gravity_field")
```

## Cannonball solar radiation pressure

Add `{Orbital.Astro.ForceModels.SolarRadiationPressure, []}` to the numerical force list.
Set `solar_radiation_pressure_area_m2` and `solar_radiation_pressure_coefficient`
on the spacecraft. Its dry and propellant masses sum to the mass used by this model.
The default analytic Sun illuminates a spherical Earth. Supply prepared geocentric
position handles as `[sun: sun, moon: moon]` for a kernel Sun and lunar shadow.
Each shared handle is evaluated once per RHS stage, including in variational propagation.

For spacecraft–Sun displacement **d** = **r** − **s** in km, acceleration in km/s² is
ν P Cr (A/m) AU² **d** / (1000 |**d**|³). The pressure P defaults to 1361/299792458 Pa.
Override it with `reference_pressure: {pressure_pa, source_label}`. The nominal solar
irradiance and solar radius (695700 km) follow [IAU 2015 B3](https://arxiv.org/abs/1510.07674).
The astronomical unit is 149597870.7 km ([IAU 2012 B2](https://www.iau.org/static/resolutions/IAU2012_English.pdf)).
The Earth radius comes from the scenario. The lunar mean radius is 1737.4 km
([IAU WGCCRE](https://doi.org/10.1007/s10569-017-9805-5)).

The visible fraction ν treats the apparent silhouettes as flat angular circles. The
mutual branch places them in an azimuthal-equidistant projection about the solar centre.
The model uses a uniform solar disc, spherical occulters and instantaneous
geometric positions. Atmospheric absorption, refraction, aberration, light time and
limb darkening are outside the model. Single-body penumbra uses the intersection of
two apparent discs. Annular containment leaves a visible fraction 1 − (b/a)² for
angular solar radius a and foreground radius b. The state Jacobian differentiates
both the inverse-square vector and ν. Full sunlight and saturated umbra have zero
illumination gradient. At the equal-radius concentric cusp the implementation chooses
the zero subgradient. The Cr sensitivity evaluates the acceleration at unit Cr,
including for a spacecraft whose configured Cr is zero.

Mutually overlapping Earth and Moon silhouettes use circular-segment integrals for the
union clipped to the Sun. Only this branch differences ν spatially, with a 0.0001 km
step. Against a 0.01 km difference the benchmark geometry gave a gradient difference
of 1.11 × 10⁻¹² km⁻¹. This is a measured example, not a global bound.

### Stepping across contacts

DOP853 checks force-declared switching margins after each accepted trial. When a
margin changes sign, it locates the first contact on the dense interpolant with
Chandrupatla, then integrates again to that boundary. The cursor carries the last
accepted signs across sample and checkpoint boundaries. Within an outer window DOP853 also searches for a negative inner margin between
positive endpoints, so a short totality can split a long step. A grazing outer
contact entirely inside a step may escape detection. RK4 samples illumination
at its fixed stages. Use a sufficiently small fixed step near contacts.

For comparisons, `locate_contacts: false` disables switching. Sorted absolute
`contact_epochs_s` can replay a common externally prescribed mesh across sensitivity
runs. Endpoint differences below use an independent 2 s capped reference with
switching disabled. RHS counts include initialization and dense output.

| Method | LEO 1 day, error (m) | RHS | GEO 7 days, error (m) | RHS |
|---|---:|---:|---:|---:|
| Automatic (default) | 0.08786 | 7007 | 0.00808 | 24941 |
| Switching disabled | 58.313 | 4718 | 0.4033 | 24299 |
| Restart at every contact | 0.08575 | 8238 | 0.01072 | 25894 |
| Internal contact endpoints | 0.08783 | 5870 | 0.00809 | 24446 |
| Uniform step cap (85 s LEO, 125 s GEO) | 9.992 | 12254 | 0.02328 | 58118 |

Contact discovery added 5888 and 30353 RHS evaluations respectively. With switching disabled the controller
accepted 393 LEO steps and 2022 GEO steps. GEO rejected three trials spanning contacts
at 41040.836 s and 131551.713 s after the start (the latter twice). LEO accepted all
trials. Automatic location and supplied contacts each accepted 489 and 2037 steps with zero rejections.

On a sunlit 1800 s GEO arc both modes needed 134 RHS calls and 11 accepted steps.
Checking the Sun and Moon once per endpoint took an additional 41.9 µs per arc
(3.8 µs per step including initialization). A 600 s fully sunlit LEO arc used
98 RHS calls and eight accepted steps in both modes, taking 367 µs with checks
disabled and 401 µs with checks enabled.

On an Apple M1 with one BEAM scheduler, repeated median measurements put state-only
J2 at 0.18–0.19 µs per RHS (baseline 0.18). With Sun and Moon third-body gravity,
shared SRP added 0.92–0.96 µs in sunlight and 1.55–1.68 µs in penumbra. The sunlit
0.5 µs target was missed. Separate evaluations took 5.54–5.90 µs in sunlight
and 6.15–6.53 µs in penumbra versus 3.70–3.97 and 4.32–4.68 µs shared.
The Earth shadow calculation alone took 0.35–0.39 µs in sunlight and 0.79–0.90 µs
in penumbra (1.43–1.53 µs with gradient). The mutually overlapping case took
12–13 µs, or 91–198 µs with gradient. Reproduce from `packages/orbital_events`
with `ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/solar_pressure.exs`.

## Cartesian covariance

`StateCovariance.new/3` accepts a Cartesian state and either `{:covariance, p}` or
`{:factor, g}`. The optional third argument lists the ordered force parameter selectors.
The first six rows use km and km/s, followed by dimensionless coefficients such as Cd or Cr.
A general square root satisfies P = G Gᵀ. The rows can be dependent and G can be dense.

```elixir
alias Orbital.Astro.{StateCovariance, Propagators.Numerical}
alias Orbital.Foundation.Matrix

g = Matrix.diagonal([0.01, 0.01, 0.01, 0.00001, 0.00001, 0.00001])
{:ok, seed} = StateCovariance.new(scenario.initial_state, {:factor, g})
{:ok, arc} =
  Numerical.propagate_covariance(scenario, forces,
    {Numerical.DOP853, [retain_steps: 4096]}, seed,
    process_noise: {:snc, [frame: :ric, psd: {1.0e-12, 2.0e-12, 1.0e-12}]},
    noise_step_s: 60)

{:ok, c} = Numerical.covariance_at(arc, 30.0)
p = StateCovariance.matrix(c)
```

Pass sorted elapsed seconds in `times:` to select the output epochs. The returned
trajectory and covariance list have the same ordering. Retained DOP853 steps support
queries from the seed epoch to the last requested offset. Exhausting the retention
limit returns an error. Deterministic propagation supports burn-parameter priors. Nonzero process noise or random walks combined with maneuvers return `:unsupported_maneuver_process_noise`.

The augmented STM carries state–parameter cross-covariance and the identity transition
for constant parameters. Independent white acceleration has spectral densities in km²/s³.
Each increment uses the constant-velocity position/velocity covariance, with RIC axes
frozen at the increment midpoint. Parameter random walks use coefficient²/s, for example
`parameter_walk: %{{:force, 1, :drag_coefficient} => {:random_walk, 1.0e-12}}`.
Noise nodes stay anchored to the seed epoch. Off-grid queries advance the preceding
node's factor through a partial increment. Reduce `noise_step_s` to check convergence
when the force gradient or local axes change appreciably over a step.

`to_local/5` and `from_local/3` transform both position and velocity errors and preserve
cross-correlations with force parameters. Rotating local coordinates require the chief's
acceleration in km/s² at the covariance epoch. Inertial local coordinates freeze the
axes for velocity. `change_frame/3` uses the caller's frame and Earth-orientation policy.

### Measured linearization limits

Each cell gives empirical position standard deviation divided by the STM prediction in
the radial and along-track directions (R / T). The ensembles use the same correlated
Cartesian factor shape on an equatorial 6,900 km J2+drag orbit. Each draw undergoes
an independent nonlinear propagation. A ratio of one means agreement.

| Initial position / velocity scale | Draws | 6 h (R / T) | 12 h (R / T) | 24 h (R / T) |
|---|---:|---:|---:|---:|
| 10 m / 1 cm/s | 2,000 | 1.005 / 1.003 | 1.001 / 1.003 | 1.015 / 1.003 |
| 100 m / 10 cm/s | 256 | 0.952 / 0.999 | 0.974 / 1.000 | 1.141 / 0.998 |
| 1 km / 1 m/s | 256 | 1.000 / 0.999 | 1.261 / 1.000 | 5.264 / 0.997 |
| 10 km / 10 m/s | 256 | 4.221 / 0.989 | 8.460 / 0.963 | 45.205 / 0.868 |

Large along-track dispersion curves around the orbit, so Cartesian radial spread can grow
well beyond the tangent-space prediction. Evaluate a representative nonlinear ensemble
when applying margins to a different orbit, seed or horizon. [Junkins, Akella and Alfriend (1996)](https://scholars.library.tamu.edu/vivo/display/n162658SE), [Vallado and Alfano (2014)](https://doi.org/10.1007/s10569-014-9531-1)

### Independent burn references

The scheduled-burn fixture contains Cartesian states and masses from Orekit
13.1.7 for a two-impulse LEO transfer, a finite LEO burn with rotating-atmosphere
drag, and a normal-axis GEO burn. The generator also records derivatives from
independently perturbed Orekit trajectories and from its parameter drivers.
The perturbations move both endpoints for a start shift and vary mass flow
with thrust at fixed Isp. Orekit uses a seven-state initial identity STM so
the driver Jacobians include the effect of mass changes on acceleration.
At 4,200 s the analytic and independently perturbed GEO cross-track thrust
derivatives both give 75.75034 km/N.

The comparison checks position and velocity blocks of each column separately.
For the analytic oracle the norm bound is 2e-9 times the reference block norm
plus 2e-10 km or 2e-13 km/s per parameter unit. The independent differences
use a looser bound (2e-7 relative plus 6e-7 km or 8e-10 km/s per unit) to
allow for the 0.25 s timing perturbation, 0.01 N thrust perturbation and
subtraction of two 1 s RK4 reference trajectories. The local Richardson
check combines central differences at two spacings to cancel leading
truncation error. Its bound is 3e-8 relative plus 3e-9 km or 5e-12 km/s
per parameter unit to allow for subtractive roundoff.

## Trajectory providers

Set `propagator` on each reference mission asset. Omission and
`{"kind":"j2"}` both select the existing Earth J2 integrator, including
native preparation, checkpoint storage and a local RK4 step between anchors.
Numerical assets take the same initial orbit fields or Cartesian
`initial_state` as J2. For example, add this member to a low-orbit asset.

```json
{
  "propagator": {
    "kind": "numerical",
    "gravity": "j2",
    "drag": {"area_m2": 2, "coefficient": 2.2},
    "position_tolerance_m": 1,
    "velocity_tolerance_m_s": 0.1
  }
}
```

The numerical source integrates once with DOP853 (120 s maximum step).
Choose `point_mass` or `j2` gravity. Optional exponential drag uses the
asset's dry mass in kg. For Earth-centred third bodies set
`"third_body": {"analytic": ["sun", "moon"]}`. Either body may be omitted.
List Sun first when using both. For precision, pass an object with
`spk_base64` containing local SPK bytes for both Sun and Moon relative to
Earth. Supply SPK coverage for the horizon plus one second on each side.

For external sources omit the initial orbit fields. Keep the asset ID,
mass and payloads. The following Elixir expressions build complete provider
values from local files. The application loading the mission must also
load the corresponding provider application.

```elixir
%{"kind" => "sgp4", "format" => "tle", "source" => File.read!("fleet.tle")}
%{"kind" => "sgp4", "format" => "omm", "source" => File.read!("vehicle.omm")}
%{"kind" => "ephemeris", "source" => File.read!("vehicle.oem")}
```

* `orbital_sgp4` uses one GP element set with WGS72 and improved mode.
  The batch transforms TEME at each epoch through the mission Earth
  orientation and celestial pole timeline. See [Vallado et al., Appendix C](https://celestrak.org/publications/aiaa/2006-6753/AIAA-2006-6753-Rev2.pdf).
* `orbital_orbit_data` accepts one Earth UTC OEM segment in EME2000 or
  J2000. Supply uniform position and velocity knots with Hermite degree 3
  or omit both interpolation fields. The mission grid must divide the
  source spacing and align with the knots. A shorter last interval is
  allowed. Subdivision preserves the supplied cubic. Both samples and
  USEABLE limits must cover the horizon. See [CCSDS 502.0-B-3, section 5](https://ccsds.org/Pubs/502x0b3e1.pdf#page=44).

### Lunar sources

For lunar numerical propagation set `"origin": "moon"`, `"gravity": "point_mass"`
and supply the local SPK in `third_body.spk_base64`. Use Cartesian
`initial_state` in lunar EME2000. Earth and Sun positions are relative to
the Moon. The Moon model has no drag, radiation pressure or gravity harmonics.
For the lower-level numerical API use `CentralBody.moon()`, `Frame.moon_eme2000()`
and Earth and Sun handles prepared with Moon observer and `:eci_j2000` axes.

For a single Moon-centred UTC OEM use the same grid restrictions as the
Earth provider, with ICRF or EME2000 axes and a local translation kernel.

```elixir
%{"kind" => "ephemeris", "origin" => "moon", "source" => File.read!("lunar.oem"),
  "spk_base64" => Base.encode64(File.read!("de440s.bsp"))}
```

Both providers transform every anchor and residual-check sample into Earth
EME2000 before packing. The parameters record the input centre, frame and
kernel SHA-256. Mission sites, illumination and scheduling retain their
Earth models. Use the [frame graph](../README.md#lunar-and-barycentric-frames)
for lunar surface access.

### Reconstruction and accuracy

`Orbital.Astro.Trajectory.Provider.prepare!/2` resolves the kind, evaluates
ordered offsets from the split UTC epoch and packs seven doubles per anchor
(elapsed seconds, J2000 position in km and velocity in km/s). Applications
register kind/module pairs under `:trajectory_providers`. A provider declares
whether it needs an initial state and returns states plus a JSON-safe source
description. Unknown or ambiguous kinds fail. No provider fetches data.

For every non-J2 source the engine stores full rows in the bounded spool
and reuses the block cache. At 30 s spacing a day takes 2,881 rows or
161,336 bytes per asset before metadata. The three interior samples per
interval are temporary. More than 65,536 total source epochs, a UTC leap
second crossing, burns and rolling-horizon extension are refused.

Position follows the two-endpoint cubic Hermite polynomial. Velocity is its
analytic derivative. At one quarter, half and three quarters of every
interval the planner measures both Euclidean residuals against the source.
Exceeding either tolerance (defaults 1 m and 0.1 m/s) raises a provider
error. Reduce the anchor spacing and rerun. These sampled maxima measure
reconstruction fidelity only. Errors can peak between samples, and GP
predictions can differ from the physical orbit by kilometres even when
interpolation agrees closely with SGP4.

Screening uses a separate acceleration bound for the reconstructed curve.
On each interval acceleration is affine, so its norm is bounded by the
larger endpoint norm. The engine takes the maximum over all intervals,
multiplies by 1 + 10⁻¹² and adds 10⁻¹² km/s² for roundoff. Native and
scalar search, limb checks and replay use the same reconstruction.

Reports with non-J2 assets record `trajectory_providers` by asset ID,
including source parameters, digests, grid and measured maxima.
`trajectory_identity_sha256` binds that evidence to the mission and study.
Snapshot validation checks the declaration and evidence. Window replay
also regenerates the selected trajectories and compares packed row digests.
