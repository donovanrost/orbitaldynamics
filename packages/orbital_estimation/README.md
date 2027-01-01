# Orbital Estimation

Fit an initial Cartesian orbit to onboard GNSS fixes and ground-station observations using weighted Gauss–Newton least squares. The scenario supplies the initial guess, spacecraft, central body and forward propagation span. Inputs and returned Cartesian states use km, km/s and explicitly tagged epochs.

```elixir
alias Orbital.Estimation
alias Orbital.Estimation.GNSS
alias Orbital.Astro.Propagators.Numerical.Gravity

covariance = GNSS.noise(0.005, 0.00005)
fixes = for {epoch, frame, position, velocity} <- navigation_solution do
  GNSS.pv(epoch, frame, position, velocity, covariance)
end

{:ok, fit} = Estimation.estimate(scenario, [{Gravity, [degree: 2]}], fixes,
  frame_policy: earth_orientation, output_epochs: [report_epoch])
```

The first measurement must be at or after the estimation epoch. Requested covariance epochs must be in the propagation time scale and inside the scenario. Check `fit.termination` for `:converged` or `:max_iterations`. A deficient design returns `{:error, :rank_deficient}`.

## GNSS input

Use `GNSS.position/5` for a three-axis position and `GNSS.pv/6` for a position and velocity. Positions and velocities are triples. Supply a symmetric positive-definite covariance as a list of rows. `GNSS.noise/1` builds isotropic position covariance, and `GNSS.noise/3` also accepts velocity sigma and a same-axis position/velocity correlation. Use the full matrix for general correlations. Options include `id:` and `enabled: false`.

The fix refers to the spacecraft centre of mass and has a corrected receiver clock. Epoch conversion uses `Epoch.convert/3`, including the GPS-to-TAI offset. Supply `time_options:` for scales requiring additional offsets. ITRF fixes require the caller’s Earth orientation parameters or timeline as `frame_policy:`. A function of the converted epoch may also return a frame policy. Preparation transforms the observation and its covariance together, including the velocity transport term. The frame tree omits precession and nutation rates.

Published LEO receiver performance spans metres to tens of metres in position. Velocity accuracy also varies by receiver and filtering. Explorer specifies under 0.1 m/s at one sigma in LEO. A product's 3-D RMS or horizontal CEP needs conversion before use as per-axis sigma. Supply covariance appropriate to the product. Temporal correlation in filtered fixes makes an independent-fix covariance optimistic. Decimate to the correlation timescale or inflate sigma using receiver-specific validation. [NASA small spacecraft GNC survey](https://www.nasa.gov/smallsat-institute/sst-soa/guidance-navigation-and-control/) · [Explorer specifications](https://gdmissionsystems.com/products/communications/spaceborne-communications/spaceborne-gps-receivers/explorer-gps-receiver)

## Prepared measurements

Mix builds the shared Estimation binding with Rust 1.91 or newer.
[Host measurements](../../docs/rust.md#prepared-estimation-measurements)
serve both `Estimation.estimate/4` and `Filter.run/4`. The ground prepares
frame data and batches transformed fixes. A callback frame policy runs
in observation order. Same-frame fixes preserve their original terms.
Prediction in those axes copies the requested state components.
Before frame selection, preparation returns `{:error, :invalid_gnss_fix}`
if any observation or covariance entry exceeds `1.0e15` in absolute value.

When frames have different origins, apply the position and velocity
offsets once to the fix. Only the linear Jacobian transforms covariance
and residuals. Earlier code added the offset to every basis vector.
For example, the [moving-origin control](test/measurement_test.exs)
now gives [400001, 2, 3, 4, 6, 6] instead of [8400001, 2, 3, 4, 26, 6]
and preserves identity covariance for a pure translation.

The native station call covers range, instantaneous and integrated range
rate, azimuth/elevation and right ascension/declination. It handles fixed
and drifting sites, both supported time tags, one, two and three-way
ranging, Niell delays and apparent elevation. Angle pairs always use the
received downlink. The caller supplies interval seconds from split epochs.
Elixir retains bias bindings, residual wrapping, editing policy and reports.
Integer-valued state components use the ground path to preserve integer
arithmetic. Observations with ionosphere, carrier inputs or frequency
measurements stay entirely with the ground model for dispersive signs,
ramp knots and split-time integration. No additional media or path model
is inferred. The [standalone example](../../examples/estimation_measurement_consumer/README.md)
uses trial estimates and prepared observations from a fit.

In a local M1 Pro trial with one BEAM scheduler, five warm runs of a
90-observation LEO arc gave median fit times of 9.29 ms before and 6.66 ms
after the switch. The extended filter took 10.26 and 5.91 ms, the unscented
filter 76.66 and 21.38 ms. One correlated terrestrial PV preparation fell
from 63.4 to 36.2 µs. Full GNSS fit timings varied across runs. These are
local measurements with the same trial inputs and byte-identical results.
Up to 16 transformed fixes run on a normal scheduler. Larger groups use
a dirty CPU scheduler. Prepared delay integers beyond the exact binary64
range retain ground evaluation.

## Ground tracking

```elixir
alias Orbital.Estimation.{Station, Tdm}
alias Orbital.Foundation.SurfaceSite

site = SurfaceSite.new!("DSS", 35.4, -116.9, altitude_km: 1.0, minimum_elevation_deg: 5)
observation = Station.new(:range, site, receive_epoch, half_range_km, [[0.005 ** 2]],
  path: :two_way, scaling: :half, biases: [{{:range_bias, site.id}, 0.0}])
{:ok, fit} = Estimation.estimate(scenario, forces, [observation | other_measurements],
  frame_policy: earth_orientation)
```

Use a catalogue `SurfaceSite` directly, or construct it with `Station.site_from_itrf(id, {x, y, z})` in WGS-84 kilometres. The mask uses geometric elevation on each traversed leg. Prepare the station with an IERS frame policy in the scenario’s Earth-centred inertial axes. The measurement supports EME2000 and GCRF. The current numerical fitting backend propagates in EME2000. A one-way downlink assumes synchronized clocks. A constant clock or transponder offset can be represented by a shared additive bias. Pass one `nil` or `{parameter_id, initial_value}` per component. Residual records preserve `station_id`.

| Kind | Observed components | Convention |
| --- | --- | --- |
| `:range` | km | Light-time path length. Two- and three-way range require explicit `:half` or `:round_trip` scaling. |
| `:range_rate` | km/s | Tag-time derivative of the phase path. Positive means receding. Same scaling as range. |
| `:integrated_rate` | km/s | Difference of path lengths over two endpoints. Supply `interval:` seconds and `reference: :start \| :middle \| :end` (direct API default end). |
| `:frequency` | Hz | Instantaneous received carrier. Direct API only. |
| `:integrated_frequency` | Hz | Mean received carrier over an integration window, using the same interval and reference options as integrated rate. |
| `:azel` | [azimuth, elevation], rad | Downlink in the station’s east-north-up frame. Azimuth increases clockwise from north. |
| `:radec` | [right ascension, declination], rad | Topocentric downlink in the propagation frame. A declared `reference_frame:` must match. |

Azimuth and right ascension residuals wrap to the nearest revolution. Undefined azimuth at zenith and RA at the pole invalidate the observation. Timing offsets in each light-time iteration remain relative to the chosen tag. Integrated rate uses the difference between the **represented** endpoint epochs. Both endpoints must lie inside the arc. A positive range `modulus:` wraps the residual to the nearest ambiguity. This requires an a priori range error below half the modulus. An incorrect ambiguity can give a small residual and evade editing.

**Atmosphere.** Supply `atmosphere: %{dry_m: 2.3, wet_m: 0.12}` to activate per-leg Niell mapping. Alternatively supply `pressure_hpa:` for Davis hydrostatic zenith delay. Wet delay defaults to zero. Either delay or pressure can be a sorted list of `{epoch, value}` samples. Interpolation is linear, with the right-hand slope at interior knots and the left-hand slope at the final sample. Preparation returns `{:error, :no_troposphere_coverage}` outside the table. Calibrations and seasonal coefficients are sampled at the tag of each endpoint. Uplink and downlink use their own geometric elevations. Instantaneous rate includes the derivative of elevation, seasonal mapping and changing zenith delay. The mapping requires positive geometric elevation. Independently enable P.834 bending with `refraction: true` for AZEL at or above the geometric horizon. The reference-atmosphere approximation was derived for site heights of 0–3 km. Equation (14) uses 0.01380 for the height-times-elevation-squared coefficient. Orekit 13.1.7 uses 0.011380, giving about 0.0016° more bending at 1 km altitude and 5° elevation. Omitting bending biases apparent radio elevation by roughly 0.09° at 10° and 0.16° at 5°. [Niell mapping](https://doi.org/10.1029/95JB03048) · [ITU-R P.834](https://www.itu.int/rec/R-REC-P.834/en)

**TDM.** Import one decoded sequential segment with the tracked spacecraft name and a map from participant names to sites.

```elixir
{:ok, measurements} = Tdm.measurements(segment, %{"DSS" => site},
  spacecraft: "SAT", scaling: :half,
  noise: %{range: 0.005, range_rate: 0.00005, integrated_rate: 0.00002, azel: [0.01, 0.02]})
```

Noise is one sigma in source units, including degrees for TDM angles. Direct station observations take a covariance matrix in internal units. TDM range accepts km, seconds (multiplied by light speed) and RU with caller-specified `km_per_ru:`. Two- and three-way scaling comes from the exchange ICD and applies to the prediction. The adapter preserves the measured full or half path. It adds signed unapplied corrections in native units and subtracts the scaled light speed times equipment delays along the traversed path. This assumes equipment delays remain in the supplied range. Constant equipment delays are omitted from rate and angle timing; the rate error from a microsecond-scale tag shift is of order range acceleration times that shift. For integrated Doppler provide the ICD’s `integration_ref:` if the segment omits it. Standalone calibration segments can be read with `Tdm.atmosphere(segment)` and passed as `atmosphere:` in a subsequent import. MAG, RCS, carrier power, SNR, temperature and humidity are ancillary. Unsupported tracking keywords return errors. [CCSDS Tracking Data Message](https://ccsds.org/Pubs/503x0b2c1.pdf)

### Coherent tracking and calibration

Use `path: :three_way` and pass a distinct `transmitter:` alongside the receiving site.
Each station can move independently. The default `tag: :receive` solves backward
from the receiver. With `tag: :transmit` the solver advances from the transmitter
(spacecraft for a one-way downlink). Both stations use their own masks. In a
three-way observation `atmosphere:` belongs to the receiver and
`transmit_atmosphere:` to the transmitter. Angles always use the receive downlink.

```elixir
{:ok, profile} = Station.Frequency.new([{start, 7.2e9}], [{start, 0.4}])
observation = Station.new(:integrated_frequency, receiver, epoch, sky_hz, [[0.01 ** 2]],
  path: :three_way, transmitter: transmitter, tag: :receive,
  uplink_hz: profile, turnaround: {880, 749}, interval: 60, reference: :middle,
  ionosphere: %{uplink: {:stec, 20}, downlink: {:vtec, 15, {:single_layer, 450, 6371}}})
```

Supply a positive constant `uplink_hz:` or prepare a profile once with separate
ordered lists of frequency and slope declarations. A frequency resets the value,
a rate sets Hz/s until the next rate, and the initial slope is zero. A lone
frequency is a constant. Other profiles begin at their first frequency and
continue to an optional `stop:` epoch. Allow enough lead time for propagation.
Outside coverage the observation is invalid. At a step the evaluator uses the
right-hand value and derivative. The measurement is nonsmooth at that point.

TDM import pairs `TRANSMIT_FREQ_n` and `TRANSMIT_FREQ_RATE_n` for the first
PATH participant with `RECEIVE_FREQ_n` for the last. The latter requires an
integration interval and reference. Supply `noise: %{integrated_frequency: sigma_hz}`.
The adapter adds FREQ_OFFSET to recover sky Hz. A separate segment can supply
`{:ok, profile} = Tdm.frequency_profile(segment, participant_index)` via
`frequency_profile:`. Supply turnaround numerator and denominator in metadata
or as `turnaround: {num, den}`. For a downlink the source is the spacecraft
beacon and the ratio is implicitly one. Frequency takes no half-path scaling.

The prediction integrates transmitted cycles between solved emission epochs,
multiplies by the turnaround ratio and divides by elapsed **receive** seconds.
START, MIDDLE and END locate the window in tag time. With TIMETAG_REF=TRANSMIT
the receive duration is the transmit interval plus the change in phase path
divided by light speed. The instantaneous multiplier is 1 − path rate/c for
receive tags and 1/(1 + path rate/c) for transmit tags. To report Doppler
shift, `Station.doppler_hz(received_hz, reference_hz, {num, den})` uses the
caller’s reference frequency or window mean and subtracts received Hz.
See [Moyer, chapters 8, 10 and 13](https://descanso.jpl.nasa.gov/monograph/series2/Descanso2_all.pdf)
and the [sealed tracking reference](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_tracking_paths/README.md).

Each optional ionosphere leg takes slant TEC or vertical TEC with explicit
single-layer height and Earth radius in km. TECU values may be constant or
ordered `{epoch, value}` samples, interpolated at each tag like the atmosphere.
`Tdm.stec(segment)` reads a standalone slant series. For elevation e the
mapping is 1/√(1 − (R cos(e)/(R + H))²). The first-order group delay in metres
is 40.3082 × 10¹⁶ × STEC/f² (f in Hz). Phase uses the opposite sign.
Range and km/s rates can use `carrier_hz: %{uplink: 2.1e9, downlink: 2.3e9}`
instead of a profile and ratio. With a profile, the geometric emission time
sets the carrier and its slope for each endpoint, scaled by the turnaround
on the downlink. The media calculation is first order, without iterating the
carrier inside the delay. Instantaneous rates include mapping, TEC and ramp
derivatives. Omit calibration options to disable those corrections.

The local spacecraft expansion targets Earth-orbit flight times. X/Y angles,
phase counts, aberration, solar plasma and relativistic clock terms are outside
this model. A one-way proper-time offset of order 3 × 10⁻¹⁰ in LEO corresponds
to about 2.4 Hz at 8 GHz. An additive Hz bias removes only the constant part.
Fixed sites omit plate motion, antenna offsets, solid-Earth and ocean loading tides. Solid-Earth tides can reach about 0.3 m. Geometric light time omits Earth Shapiro delay (order 1 mm per leg in LEO and 1–2 cm at GEO) and proper-time corrections.

### Time-dependent tracking coordinates

Use a [StationMotion.Site and model map](../orbital_astro/README.md#tracking-station-motion)
for either moving station. Pass the same site to `Station.new/6` or in the station
catalogue for `Tdm.measurements/3`. Both batch estimation and filtering accept
`station_motion: motion, frame_policy: timeline`. A plain `SurfaceSite` remains
fixed even in a mixed catalogue. Omitting `station_motion` holds the exact ITRF
reference vector fixed.

Select `:plate`, `:solid`, `:ocean` and `:pole` independently. For a centre-of-mass
orbit select CMC=YES loading coefficients. The configuration records the model
identifiers, site reference data, loading digest and prepared source identities.
The [conventions and verification notes](../orbital_astro/README.md#tracking-station-motion)
explain the STEP2 and TDFRPH angle choices, the published P1 sign and the
duplicated fourth DEHANTTIDEINEL example.

Preparation shares each epoch across observations. Each integrated observable uses
both displaced endpoints. During the light-time solve, each station drifts at its
instantaneous ITRF velocity inside the frozen-spin rotation. Azimuth, elevation,
mask and atmospheric corrections retain the reference geodetic axes and height.
Custom measurement models can implement `prepare_many/2` to return a result
per input in order.

From this package run `mix run ../orbital_bench/dev/station_estimation.exs measured`
for single-observable timings and `mix run ../orbital_bench/dev/station_motion.exs`
for sparse batches. Append `fit` to the latter for a 1,116-observation fit.
Set `OCEAN_NIF` to the built library path without its suffix to benchmark native
loading. The benchmark applies two sample spectra to synthetic stations.

**Validation domain.** In one-hour full-force LEO and GEO arcs sampled once per minute, the cubic tag-local shift included central jerk and J2 acceleration. At 12 ms in LEO and 150 ms in GEO, the respective worst position errors against dense propagation were 0.0079 and 0.000075 mm, and the worst velocity errors were 0.0026 and 0.0010 mm/s. Frozen-spin station rotation over twice each light time differed from a fresh frame transform by at most 0.00069 and 0.0071 mm. Reproduce with `mix run ../orbital_bench/dev/estimation.exs shift` from this package using the benchmark’s native full-force dependencies. The approximation assumes smooth motion during signal transit. [Independent Orekit comparisons](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_station_measurements/README.md)

## Measurement models

Pass a measurement struct implementing `Orbital.Estimation.Measurement`, or `{module, input}`. The prepare callback returns a `%Measurement{}` with observed components, covariance, component units, original epoch and frame, and a list of required epochs converted to the propagation time scale. Its `parameters` map binds measurement parameter identities to initial values. Repeated identities share an estimate.

The evaluate callback receives the prepared record, states indexed by epoch and current parameter values. Return `{:ok, %{predicted: values, state_partials: [{epoch, h}], parameter_partials: %{id => column}}}`. Each Cartesian block has one row per observation component and six columns. Multiple blocks add by the chain rule. Prepared measurements may specify `periods` with one entry per component. A positive period wraps differences to the nearest branch. A nil entry, zero, or an omitted list uses ordinary subtraction. Return `{:invalid, reason}` for unavailable geometry.

## Estimation and output

One variational propagation samples the sorted measurement and reporting epochs in each linearization. DOP853 interpolates inside accepted steps. Supply `integrator:` to tune its errors or step cap. Dynamic parameter selectors use the numerical propagator’s indexed syntax, for example `force_parameters: [{:force, 1, :drag_coefficient}]`. The selected force declares the field in its `estimable_parameters` description and implements the variational partials for it. The field must have a finite nominal value on the spacecraft. A field declared by two forces is ambiguous because changing the spacecraft updates both accelerations.

The unknowns are initial position, initial velocity, selected force parameters in caller order and measurement parameters in term order. An optional `prior: %{mean: vector, covariance: matrix}` uses this complete layout. The prior stays at its original mean across iterations. Cholesky triangular solves whiten observation and prior equations. Householder reflections accumulate blocks of 64 whitened rows into a triangular square-root information factor. Givens rotations finish the partial block. This preserves the condition number of the scaled design through orthogonal elimination. Scaling uses prior standard deviations when supplied, otherwise 1 km, 0.001 km/s and one native unit per parameter. See Tapley, Schutz & Born, *Statistical Orbit Determination*, chapters 4–5, Montenbruck & Gill, *Satellite Orbits*, chapters 7–8, Bierman, *Factorization Methods for Discrete Sequential Estimation*, and Vallado, *Fundamentals of Astrodynamics and Applications*, chapter 10.

Each fit begins with at least one warm-up update. Thereafter the whole fix is edited when its squared whitened residual exceeds the dimension-specific threshold. The approximate 99.73% chi-square limits are 9.00, 11.83, 14.16 and 20.06 for one, two, three and six components. This screens prefit residuals. Edited fixes can return on any later iteration. Set `warmup:`, override `thresholds:` with a map by dimension, or set `editing: false`. Custom dimensions require a threshold when editing is enabled.

Convergence requires a stable accepted set and a small dimensionless correction, measured as the RMS of the correction in information-factor coordinates (default `tolerance: 0.001`). If `normalized_correction` plateaus or oscillates while the accepted set stays stable, compare the integration error with the formal precision of the data. Tighten the integrator and try a smaller maximum step. On the synthetic one-day, ten-second full-force arc, a 30 s cap with `rel: 1.0e-14, abs_position_km: 1.0e-8, abs_velocity_km_s: 1.0e-11` reached the default correction tolerance in two updates. Tightening the three tolerances alone did not resolve the plateau. Corrections below one formal sigma can jitter at the integration floor. These cost increases leave the estimate available at the update limit. The default update limit is ten. Two consecutive prior-inclusive cost increases on the same accepted set, each following an update whose normalized correction was at least one, produce `{:error, {:diverged, history}}`. A full Gauss–Newton step can also leave the domain of a force model and return its typed error. Configure these bounds with `max_iterations:` and `divergence_limit:`. Estimates, residuals, covariance and correlation describe the same final evaluation. Formal covariance assumes the supplied noise scale and dynamics model. It includes parameter cross-covariances and is not rescaled by the empirical residual RMS.

`Result.parameter_order` names the columns after the six Cartesian components. `mapped_covariances` contains joint covariance at the requested epochs, using the state transition matrix and force sensitivities with constant parameter dynamics. `Result.map_covariance/2` also accepts six supplied transition rows. Residual records retain input indices, ids, tags, original axes and units. Batch records whiten residuals with measurement covariance R. Their whitened RMS is distinct from the sequential filter’s innovation RMS, which uses S = HPHᵀ + R. Whitened residuals use Cholesky ordering. Per-component summary statistics cover accepted measurements, grouped by type, frame and units. History reports cost, WRMS, normalized correction and measurement counts. Enable `profile: true` for microsecond stage timings.

## Batch result and replay

Mix builds the [shared binding](native/estimation/src/fit.rs) with Rust 1.91
or later. The [standalone replay](../../examples/estimation_fit_consumer/README.md)
uses prepared measurements and variational samples. A fit prepares its
constant inputs once. Each GNSS or station arc then uses one dirty CPU
fit call per evaluation. Enabled custom callbacks require an extra call
to settle the prior and preceding rows before invoking user code. An
edited observation never needs valid partials.

With profiling enabled, `propagation_us` covers variational sampling.
`evaluation_us` covers model evaluation, packing and record assembly.
`qr_us` covers all fit calls including whitening, QR, solution, convergence
and terminal covariance recovery. `solution_us` covers terminal report
assembly and statistics. Compare the sum of the last three across versions.
On a local M1 Pro with one BEAM scheduler the median sum for 3,601 PV
fixes fell from 123.0 to 34.3 ms over five warm runs. For 27 custom
linear observations with two evaluations the 56 calls took a median
0.45 ms in total. Short station wall times varied with propagation.

Use the last evaluated state at the scenario epoch and in the scenario
frame. The joint covariance uses km, km/s and the parameter units in
`configuration.parameter_units` in the order given above. Each element
has the product of its two axis units. Pair `reporting_states` and
`mapped_covariances` by the same requested epoch. Preserve the input pins
and solution digest from Evidence. Check `:converged` explicitly before
using a result that requires convergence. A successful `:max_iterations`
fit still carries uncertainty. Failures include `:rank_deficient`,
`{:diverged, history}`, `:numerical_overflow` and
`{:measurement, index, :invalid_partials}` with zero-based indices.
The study supports explicit replay of pinned inputs after loss and
rejects checkpoint and resume options. A batch fit confers no freshness
guarantee, pointing knowledge or command authority.

## Independent spacecraft

Prepare immutable gravity fields, ephemerides and weather tables once. Independent fits can share these inputs. Choose concurrency for the host and bound memory by consuming results as they complete in input order.

```elixir
Task.async_stream(arcs, fn {scenario, fixes} ->
  Orbital.Estimation.estimate(scenario, shared_forces, fixes)
end, max_concurrency: workers, ordered: true, timeout: :infinity)
```

Run `tools/test --jobs 1 orbital_estimation` at the repository root. The offline tests cover correlated noise, a fixed prior, mixed frames, outlier restoration, force and measurement parameters, Monte Carlo covariance consistency and the [independent Orekit fit](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_batch_pv/README.md). The [benchmark](../orbital_bench/dev/estimation.exs) also regenerates the synthetic full-force truth fixture from a degree-70 field, NRLMSISE-00, Sun/Moon ephemerides and cannonball SRP.

## Sequential estimation

The [one-minute GNSS study](docs/navigation_step.md) now includes a [bounded host replay](docs/navigation_step.md#host-experiment) and [experimental estimate contract](docs/navigation_contract.md). The ground filter remains the supported implementation.

`Orbital.Estimation.Filter.run/4` estimates the current Cartesian state and parameters from the same GNSS, station, and custom observations as the batch fit. Supply a positive-definite joint covariance about the scenario’s initial state, spacecraft fields and initial measurement parameters. Its axis order is position in km, velocity in km/s, selected force parameters in caller order, then shared measurement parameters in term order.

```elixir
{:ok, result} =
  Orbital.Estimation.Filter.run(scenario, forces, measurements,
    covariance: initial_covariance,
    force_parameters: [{:force, 1, :drag_coefficient}],
    process_noise: {:snc, frame: :ric, psd: {1.0e-13, 1.0e-11, 1.0e-13}},
    parameter_noise: %{{:force, 1, :drag_coefficient} => {:random_walk, 1.0e-10}},
    smoother: true
  )
```

**Native measurement update.** Mix builds the [Estimation binding](native/estimation/src/filter.rs) with Rust 1.91 or newer. Both methods use one dirty CPU call per valid enabled observation. The [standalone example](../../examples/estimation_filter_consumer/README.md) shows how to supply recorded priors and residuals. The ground loop evaluates each model against the current estimate, including tied observations. Prediction, sigma points, process noise and smoothing still run through the existing Elixir paths. With profiling enabled, `factor_update_us` now includes the extended projection and original-axis diagnostics. Compare `observation_us` for the entire call including evaluation and postfit.

**Estimates and innovations.** Nodes include the initial epoch, declared measurement epochs and requested `output_epochs`. Each contains the post-update physical vector and its authoritative lower-triangular covariance factor. Use `Orbital.Estimation.Filter.Result.covariance(node, :filtered)` or `:smoothed` to expand a dense covariance on demand. Row *i* of `covariance_factor` contains its first *i* entries, counting from one. Compute directional variance as ‖hL‖² using this factor. Dense binary64 covariance can lose a tightly constrained direction when the largest variance exceeds it by sixteen orders of magnitude. The top-level state, parameters and covariance describe the final filtered estimate. With `smoother: true`, the backward RTS pass adds `smoothed` and `smoothed_factor` to each node. Use `history: false` for a single final node and aggregate statistics. This mode omits observation records and requires smoothing to be off.

Observations are processed at the latest epoch they require. Ties follow input order, with each nonlinear model evaluated at the current corrected state. Each record carries its input index and original time tag, frame and units. `raw` is observed minus predicted with the model’s angular or range wrap, `innovation_covariance` is S in the measurement’s original axes, and `whitened` is the innovation solved against S’s Cholesky factor. The squared norm is NIS. Editing gates the entire observation on NIS before committing its update, using the dimension-specific `thresholds` from batch estimation. `postfit` uses the state immediately after that observation and `smoothed` uses all accepted observations. Disabled, geometrically invalid and edited observations retain their status. Integrated range rates retain a correlated copy of each required earlier state until its last use. This supports overlapping counts and measurements inside a count interval. Smoothing an enabled multi-epoch observation returns `{:error, :multi_epoch_smoothing_unsupported}`. Supply a maneuver-free scenario for each filter arc.

**Propagation and noise.** The default `relinearize: {:deviation, 0.01, 1.0e-5}` propagates a nominal variational trajectory over up to 64 upcoming epochs. State and constant-parameter deviations map through the local transition and sensitivity columns. The reference restarts at a window boundary or when the correction exceeds the position or velocity norm threshold. `:every_update` uses classical EKF propagation, restarting from the corrected state. `:never` keeps the original nominal trajectory across windows. The filter defaults to DOP853 with a 30 s maximum step, relative tolerance 1e-13 and absolute tolerances of 1e-10 km and 1e-13 km/s. `integrator:` overrides these settings.

With nil process noise and constant parameters, prediction transports the prior factor through the STM alone. SNC treats each acceleration as continuous white noise with PSD in km²/s³. Integrating acceleration for velocity and integrating (Δt − t) times acceleration for position gives the drift covariance blocks Qrr = DΔt³/3, Qrv = DΔt²/2 and Qvv = DΔt. D is the inertial spectral-density matrix. For `:ric`, the radial, in-track and cross-track axes rotate into inertial coordinates at each subinterval midpoint. The filter transports independent noise factors through subsequent subinterval STMs. The drift formula is exact for rectilinear motion and approximate under orbital forces. Over a twelve-hour GEO gap the largest covariance difference, normalized by component sigmas against a 15 s reference, fell from 6.38e-4 with 600 s subintervals to 5.98e-6 with the default `noise_step_s: 60`.

A parameter random walk takes its PSD in native units squared per second, including for station biases. Its mean remains constant during prediction. With starting injection column e and propagated column c, the subinterval approximates the response by linear interpolation. Integrating the outer product gives qΔt times the sum of mmᵀ and (c−e)(c−e)ᵀ/12, where m = (c+e)/2. This retains orbit–parameter cross terms and gives exactly qΔt for a bias variance.

**Numerical evidence.** Prediction, observation updates and smoothing use orthogonal triangularization of covariance factors. On GEO after a 12 h gap and a 1 mm range observation, the dense Joseph update matched the reference entries within 8.1e-15 in normalized units, yet a subsequent range failed on the fourth observation along the same line of sight. The square-root filter continued through all four and reproduced the analytic range-direction variance of 2.5e-13 km². After the first update its smallest covariance eigenvalue, computed from the singular values of the factor, was 9.86e-13. Expanding the covariance first gave a numerical eigenvalue of −4.41e-11. In LEO with a 10 km prior and 1 cm position fixes, the corresponding smallest eigenvalue was 1.00e-10. Subtractive, Joseph and square-root updates had normalized entry errors of 1.60e-4, 2.6e-16 and 7.9e-10 respectively. [NASA Navigation Filter Best Practices, chapter 8](https://ntrs.nasa.gov/citations/20250002787) · [Kaminski, Bryson & Schmidt, square-root filtering](https://doi.org/10.1109/TAC.1971.1099816)

In 1,000 fixed-seed trials per regime, the mean terminal NEES was 5.821 for LEO GNSS and 6.016 for GEO range. Fixed-epoch NIS means were 6.069 and 0.958 respectively. The tests use one sample per independent run for each statistic. The rectilinear smoother agrees with the correlated batch posterior to roundoff. On nonlinear LEO PV with estimated Cd and GEO station data with a range bias, the smoothed initial estimates differed from batch by at most 0.00143 and 3.1e-9 posterior sigma respectively. On full-force synthetic truth with reduced J2 and exponential-drag filter dynamics, all 183 position components lay within their three-sigma envelopes. [Pinned Orekit KalmanEstimator and RTS references](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_sequential/README.md)

### Unscented filter

Pass `method: :unscented` to `Filter.run/4` for a scaled symmetric unscented transform over the joint Cartesian and parameter state. The default method is `:extended`. The optional `sigma_points: [alpha: 1.0, beta: 2.0, kappa: 0.0]` sets the spread and weights. Alpha must be positive, and beta and kappa must be nonnegative. Very small spreads can make trajectory differences comparable to integration or floating-point error. The unscented method propagates from each corrected estimate and accepts maneuver-free scenarios. Reference-window options apply only to the extended method.

Each interval needs up to 13 distinct trajectories for a Cartesian state, plus two per force coefficient. Sigma points for measurement biases and cloned epochs share their centre trajectory when their physical inputs coincide. The mean comes from the pair midpoints. The square-root update uses pair differences for state–measurement cross-covariance and adds the centered pair midpoints as covariance-factor columns. This gives a QR update with positive factors even when the central covariance weight is negative. The UKF applies the shared additive noise factor at each noise subinterval and redraws points from the resulting covariance before continuing. This carries noise through the subsequent nonlinear dynamics. Only force-coefficient random walks need a local sensitivity, obtained from the physical sigma differences. For a 12 h GEO gap with a 1 m and 1 µm/s prior, UKF and EKF covariances agreed to 1.9e-6 normalized error at 60 s subdivision. The unscented smoother composes each subinterval’s backward conditional without retaining the intermediate nodes. The measurement update redraws points from the full noisy prior. The joint-factor smoother uses the cross-covariance from the prediction points. [Continuous–discrete unscented filtering](https://doi.org/10.1109/TAC.2007.904453) · [Scaled unscented filtering](https://doi.org/10.1002/0471221546.ch7) · [Unscented smoothing, §9.3](https://users.aalto.fi/~ssarkka/pub/cup_book_online_20131111.pdf)

Periodic measurements use a local chart about the central prediction. All sigma predictions must fit on one local branch. The filter wraps the observed-minus-mean innovation before gating. An invalid centre retains the model’s reason. An invalid off-centre point gives the observation status `:invalid` with reason `:sigma_point_invalid`.

Against independent Orekit 13.1.7 unscented estimates, the maximum state-component difference was 3.5e-9 posterior standard deviations for PV and 0.00401 for station range and range rate. The largest covariance differences normalized by the corresponding standard deviations were 2.0e-9 and 9.5e-8. The LEO Cd and GEO range-bias examples agreed with the EKF within 0.00048 posterior standard deviations across filtered and smoothed nodes. The 1,000-trial terminal NEES and fixed-epoch NIS matched the extended-filter results above to three decimals. [Pinned unscented reference](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_unscented/README.md)

In 500 paired LEO trials with 1 km and 1 m/s initial uncertainty and a 24 h gap, the mean position projected onto the nominal radial axis was 6,788.74 km (Monte Carlo standard error 0.75 km). The UKF predicted 6,788.82 km and the EKF 6,800.00 km. Empirical radial spread was 16.74 km, compared with 22.95 km for the UKF and 4.64 km for the EKF. After three two-way station ranges at 15 s intervals with gating disabled, position RMS was 296 km for the UKF and 1,825 km for the EKF. Both filters accepted all three measurements in every trial. The paired reduction was 1,529 ± 40 km (one standard error). Mean posterior NEES was 5.35 and 1.15e11 respectively. This short range-only pass leaves substantial position uncertainty. [Reproduce the experiment](../orbital_bench/dev/unscented_reacquisition.exs)

### Sequential performance

From `packages/orbital_estimation`, run `ERL_FLAGS='+S 1:1' mix run ../orbital_bench/dev/estimation.exs filter day`. Substitute `noise`, `kernels` or `batch` for the other single-scheduler measurements. For the fleet benchmark use `ERL_FLAGS='+S 8:8'` and `filter fleet`. These runs use the prepared native gravity and MSIS providers described above.

On an Apple M1 with OTP 29.0.5 and Elixir 1.20.4, the one-day case uses 8,641 ten-second PV measurements, degree-70 gravity, drag, Sun/Moon gravity and SRP. It estimates eight components including Cd and Cr, with deterministic dynamics and a common prior. The largest component difference between default and classical filtered estimates across all nodes was below 0.00005 posterior sigma. Wall times are single runs and include result construction. Retained sizes count BEAM heap words in the returned result.

| Mode | Wall time | Retained result |
| --- | ---: | ---: |
| Classical EKF | 38.9 s | 32.5 MiB |
| Default windowed EKF | 10.2 s | 32.5 MiB |
| Fixed reference | 8.88 s | 32.5 MiB |
| Default with RTS | 15.8 s | 47.3 MiB |
| Converged batch, two updates | 18.2 s | — |

On a one-hour run with RIC acceleration noise, drifting Cd and smoothing, 212 of 407 ms went to propagation, 30 ms to assembling transitions, 2.9 ms to process-noise accumulation, 47 ms to orthogonal observation updates, 6 ms to other observation work and 44 ms to the backward pass. The remaining time includes covariance prediction, result construction and statistics. The deterministic one-hour batch fit measured 181 ms before and 178 ms after the shared preparation and statistics changes, using five warm runs.

On an M1 Pro with a single BEAM scheduler, seven groups of 160 six-component identity design updates gave median times of 36.5, 57.8, 90.5 and 128.3 µs in the frozen Elixir implementation for state widths 6, 9, 12 and 15. The native calls including conversion took 11.1, 12.7, 14.8 and 16.6 µs. For five warm one-hour RIC and Cd random-walk runs with smoothing, median wall time changed from 396 to 354 ms and inclusive observation time from 47.1 to 11.7 ms. Wall ranges overlapped (394–412 and 354–474 ms). A 13-fix unscented arc changed from 98.7 to 90.8 ms median. These local samples exclude first use.

In the earlier Elixir benchmark a six-component measurement update took 42, 74, 113 and 168 µs for state dimensions 6, 9, 12 and 15. For a ten-second full-force interval, 13 separate state-only propagations took 28.2 ms versus 6.12 ms for one six-state variational propagation. The independent-filter benchmark processed 64 ten-minute arcs in 2.01 s, 0.527 s and 0.432 s at one, four and eight schedulers.

### Unscented performance

Run `filter unscented` for three full-force days per state dimension and method, and `filter sigma_arcs` for the propagation-only comparison. Both use the benchmark command above with one scheduler. The UKF restarts at every measurement. For DOP853 intervals of up to 30 s it proposes the interval as the initial step when the caller has not supplied one. The step cap, embedded error test and contact handling still apply.

For 13 full-force trajectories over 10 s, automatic step initialization took 29.2 ms with individual arcs and 30.2 ms through the fleet. Proposing the interval reduced these to 6.11 and 5.91 ms. Over 8,640 intervals sampled around a propagated LEO orbit these paths took 52.5 and 50.6 s. Nine alternating ten-minute filter runs gave medians of 362 ms through the fleet and 387 ms individually for six state components. With estimated Cd the respective times were 467 and 440 ms. Independent arcs agreed with tighter integration to 8.0e-13 normalized covariance in the 12 h GEO test.

On an Apple M1 with OTP 29.0.5 and Elixir 1.20.4, three full-force days with 8,641 PV fixes gave the following median wall times for the individual-arc implementation. The last three columns show the profile from the median UKF run. Prediction includes sigma construction, integration and moment assembly. Factor time combines prediction QR and the array update.

| Axes | Windowed EKF | UKF, individual arcs | UKF / EKF | Sigma prediction | Measurement projection | Factor work |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Cartesian (6) | 9.13 s | 55.47 s | 6.07× | 53.30 s | 0.40 s | 1.21 s |
| Cartesian and Cd (7) | 9.85 s | 62.31 s | 6.33× | 59.80 s | 0.59 s | 1.34 s |

Across three complete six-axis days, the prepared fleet took 75.33–91.18 s (median 89.91 s), compared with the 55.47 s individual-arc median. The filter uses individual arcs for both state dimensions.

Propagation and moment assembly account for over 95% of elapsed time. Measurement projection takes about 1%. In eleven paired microbenchmarks over all 8,641 orbit samples, stage-environment preparation took a median 29.7% of the complete force evaluation. Even if thirteen members used identical stages, sharing could remove at most twelve thirteenths of that work, about 27% of the force cost. At the measured ratios, that saving alone would still exceed the 4× target. Each of the 13 or 15 distinct member states requires its own state-dependent acceleration. The additional cost buys the nonlinear forecast and measurement moments quantified above. Wall times varied with load on the shared host.

With process noise, the 12 h GEO test took 0.53 s for 720 subintervals at the default 60 s noise step. The 600 s and 15 s grids took 0.17 s and 0.88 s for 72 and 2,880 subintervals. These figures use the test’s J2 dynamics.

## Publishing OD evidence

`Orbital.Estimation.Evidence.build(result, history: true)` returns
`{:ok, %{solution: solution, residuals: rows, history: nodes}}`. Batch fits
produce two products. Sequential fits optionally publish retained filter and
smoother nodes. Run the filter with its default observation retention when you
need an evidence product. A final-only fit returns `{:error, :observations_not_retained}`
from the builder. Its retained aggregates omit pre-gate NIS, station and track breakdowns, and intermediate reporting epochs. Use `Evidence.encode/1` and `Evidence.decode/1` for canonical
JSON interchange and `Orbital.Artifact.Encoding.content_digest/1` for a logical
product identity. File-input pins identify the exact original bytes.

The solution contains the frame, time scale, ordered state and parameter axes,
effective settings, fit diagnostics and requested covariance epochs. Cartesian
coordinates use km and km/s. Joint lower triangles are packed row by row.
For a batch covariance, reflect the triangle across the diagonal. For a filter
factor, fill the upper triangle with zero and form L·Lᵀ. The final smoothed
state equals the final filtered state. Smoothed reporting epochs use smoothed
factors. `Orbital.Estimation.Evidence.Product.covariance/1` expands either form.

Residuals preserve the original measurement epoch and scale. The dictionary
code at row i indexes its corresponding zero-based dictionary. Adjacent
component offsets bound each row. Each vector column also has its own offsets.
Equal consecutive vector offsets indicate a missing vector. Numeric values use
IEEE 754 binary64, little-endian, in base64. For example, Python can read a
column with `numpy.frombuffer(base64.b64decode(column["data"]), dtype="<f8")`.
Batch initial and final O−C are in measurement units. Batch whitening uses R.
Filter whitening uses the pre-update innovation covariance S, packed by lower
rows in its own vector column. Component statistics summarize accepted rows
and use population standard deviations. The filter NIS sum includes every
valid pre-gate innovation, including measurements that exceed the gate.

`Product.markdown(bundle)` renders the fit report. `Product.opm(solution,
metadata, :xml | :kvn)` exports the Cartesian state and marginal covariance.
Supply `:object_name`, `:object_id`, `:originator` and UTC `:creation_date` in
the metadata map. The [study package](../orbital_estimation_study/README.md)
provides the runnable manifest and a pinned example.

### Evidence performance

Single-scheduler one-day full-force arc with 8,641 GNSS PV fixes and eight axes.
Reproduce from this package with `ERL_FLAGS='+S 1:1' mix run
../orbital_bench/dev/estimation.exs filter evidence`. Build includes computing the
referenced digests. Write includes encoding and local file I/O. Read includes
decoding and validation. Columns below give elapsed milliseconds and decimal MB.
Both measurements use identical fit results.

| Fit and encoding | Build ms | Write all ms | Read all ms | Solution bytes | Residual MB | History MB |
|---|---:|---:|---:|---:|---:|---:|
| Batch, base64 | 134 | 58 | 87 | 8,450 | 2.17 | — |
| Batch, JSON numbers | 123 | 57 | 91 | 8,450 | 3.80 | — |
| Filter, base64 | 219 | 25 | 100 | 8,160 | 4.18 | — |
| Filter, JSON numbers | 210 | 138 | 188 | 8,160 | 8.00 | — |
| Filter + history, base64 | 282 | 39 | 158 | 8,237 | 4.18 | 4.27 |
| Filter + history, JSON numbers | 297 | 258 | 335 | 8,237 | 8.00 | 8.25 |
| Smoothed filter, base64 | 192 | 19 | 118 | 8,168 | 4.76 | — |
| Smoothed filter, JSON numbers | 158 | 119 | 197 | 8,168 | 9.16 | — |
| Smoothed filter + history, base64 | 315 | 30 | 232 | 8,245 | 4.76 | 8.32 |
| Smoothed filter + history, JSON numbers | 431 | 228 | 343 | 8,245 | 9.16 | 16.32 |

Base64 reduces total day-case bytes for all three methods. With full node
history, filter and smoother artifact handling exceeded the 5% time objective
on this run. With default products, filter handling used 4.6% of solver time and smoothing used 6.1%. Solver wall times before and after diagnostic capture were 15.61
and 13.47 s for batch, 10.17 and 7.49 s for filter, and 13.93 and 5.34 s for
smoothing. The before and after timings are not comparable because shared-host load varied between runs. The corresponding one-hour
batch medians over five warm runs were 177.5 and 175.7 ms.
