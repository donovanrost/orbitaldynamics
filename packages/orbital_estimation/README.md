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
| `:range` | km | Light-time path length. Two-way range requires explicit `:half` or `:round_trip` scaling. |
| `:range_rate` | km/s | Receive-time derivative of the path. Positive means receding. Same two-way scaling. |
| `:integrated_rate` | km/s | Difference of path lengths over two endpoints. Supply `interval:` seconds and `reference: :start \| :middle \| :end` (direct API default end). |
| `:azel` | [azimuth, elevation], rad | Downlink in the station’s east-north-up frame. Azimuth increases clockwise from north. |
| `:radec` | [right ascension, declination], rad | Topocentric downlink in the propagation frame. A declared `reference_frame:` must match. |

Azimuth and right ascension residuals wrap to the nearest revolution. Undefined azimuth at zenith and RA at the pole invalidate the observation. Timing offsets in each light-time iteration remain relative to the receive tag. Integrated rate uses the difference between the **represented** endpoint epochs. Both endpoints must lie inside the arc. A positive range `modulus:` wraps the residual to the nearest ambiguity. This requires an a priori range error below half the modulus. An incorrect ambiguity can give a small residual and evade editing.

**Atmosphere.** Supply `atmosphere: %{dry_m: 2.3, wet_m: 0.12}` to activate per-leg Niell mapping. Alternatively supply `pressure_hpa:` for Davis hydrostatic zenith delay. Wet delay defaults to zero. Either delay or pressure can be a sorted list of `{epoch, value}` samples. Interpolation is linear, with the right-hand slope at interior knots and the left-hand slope at the final sample. Preparation returns `{:error, :no_troposphere_coverage}` outside the table. Calibrations and seasonal coefficients are sampled at the receive tag of each endpoint. Uplink and downlink use their own geometric elevations. Instantaneous rate includes the derivative of elevation, seasonal mapping and changing zenith delay. The mapping requires positive geometric elevation. Independently enable P.834 bending with `refraction: true` for AZEL at or above the geometric horizon. The reference-atmosphere approximation was derived for site heights of 0–3 km. Equation (14) uses 0.01380 for the height-times-elevation-squared coefficient. Orekit 13.1.7 uses 0.011380, giving about 0.0016° more bending at 1 km altitude and 5° elevation. Omitting bending biases apparent radio elevation by roughly 0.09° at 10° and 0.16° at 5°. [Niell mapping](https://doi.org/10.1029/95JB03048) · [ITU-R P.834](https://www.itu.int/rec/R-REC-P.834/en)

**TDM.** Import one decoded sequential segment with the tracked spacecraft name and a map from participant names to sites.

```elixir
{:ok, measurements} = Tdm.measurements(segment, %{"DSS" => site},
  spacecraft: "SAT", scaling: :half,
  noise: %{range: 0.005, range_rate: 0.00005, integrated_rate: 0.00002, azel: [0.01, 0.02]})
```

Noise is one sigma in source units, including degrees for TDM angles. Direct station observations take a covariance matrix in internal units. TDM range accepts km, seconds (multiplied by light speed) and RU with caller-specified `km_per_ru:`. Two-way scaling comes from the exchange ICD and applies to the prediction. The adapter preserves the measured full or half path. It adds signed unapplied corrections in native units and subtracts the scaled light speed times equipment delays along the traversed path. This assumes equipment delays remain in the supplied range. Constant equipment delays are omitted from rate and angle timing; the rate error from a microsecond-scale tag shift is of order range acceleration times that shift. For integrated Doppler provide the ICD’s `integration_ref:` if the segment omits it. Standalone calibration segments can be read with `Tdm.atmosphere(segment)` and passed as `atmosphere:` in a subsequent import. MAG, RCS, carrier power, SNR, temperature and humidity are ancillary. Unsupported tracking keywords return errors. [CCSDS Tracking Data Message](https://ccsds.org/Pubs/503x0b2c1.pdf)

The models cover receive-tagged Earth-orbit observations. Three-way paths, transmit tags, X/Y angle conventions, carrier frequencies, ramps, phase counts, ionosphere and aberration require additional models. Fixed sites omit plate motion, antenna offsets, solid-Earth and ocean loading tides. Solid-Earth tides can reach about 0.3 m. Geometric light time omits Earth Shapiro delay (order 1 mm per leg in LEO and 1–2 cm at GEO) and proper-time corrections.

**Validation domain.** In one-hour full-force LEO and GEO arcs sampled once per minute, the cubic tag-local shift included central jerk and J2 acceleration. At 12 ms in LEO and 150 ms in GEO, the respective worst position errors against dense propagation were 0.0079 and 0.000075 mm, and the worst velocity errors were 0.0026 and 0.0010 mm/s. Frozen-spin station rotation over twice each light time differed from a fresh frame transform by at most 0.00069 and 0.0071 mm. Reproduce with `mix run ../orbital_bench/dev/estimation.exs shift` from this package using the benchmark’s native full-force dependencies. The approximation assumes smooth motion during signal transit. [Independent Orekit comparisons](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_station_measurements/README.md)

## Measurement models

Pass a measurement struct implementing `Orbital.Estimation.Measurement`, or `{module, input}`. The prepare callback returns a `%Measurement{}` with observed components, covariance, component units, original epoch and frame, and a list of required epochs converted to the propagation time scale. Its `parameters` map binds measurement parameter identities to initial values. Repeated identities share an estimate.

The evaluate callback receives the prepared record, states indexed by epoch and current parameter values. Return `{:ok, %{predicted: values, state_partials: [{epoch, h}], parameter_partials: %{id => column}}}`. Each Cartesian block has one row per observation component and six columns. Multiple blocks add by the chain rule. A model can return `:residual` to wrap angular differences. The default is observed minus predicted. Return `{:invalid, reason}` for unavailable geometry.

## Estimation and output

One variational propagation samples the sorted measurement and reporting epochs in each linearization. DOP853 interpolates inside accepted steps. Supply `integrator:` to tune its errors or step cap. Dynamic parameter selectors use the numerical propagator’s indexed syntax, for example `force_parameters: [{:force, 1, :drag_coefficient}]`. The selected force declares the field in its `estimable_parameters` description and implements the variational partials for it. The field must have a finite nominal value on the spacecraft. A field declared by two forces is ambiguous because changing the spacecraft updates both accelerations.

The unknowns are initial position, initial velocity, selected force parameters in caller order and measurement parameters in term order. An optional `prior: %{mean: vector, covariance: matrix}` uses this complete layout. The prior stays at its original mean across iterations. Cholesky triangular solves whiten observation and prior equations. Householder reflections accumulate blocks of 64 whitened rows into a triangular square-root information factor. Givens rotations finish the partial block. This preserves the condition number of the scaled design through orthogonal elimination. Scaling uses prior standard deviations when supplied, otherwise 1 km, 0.001 km/s and one native unit per parameter. See Tapley, Schutz & Born, *Statistical Orbit Determination*, chapters 4–5, Montenbruck & Gill, *Satellite Orbits*, chapters 7–8, Bierman, *Factorization Methods for Discrete Sequential Estimation*, and Vallado, *Fundamentals of Astrodynamics and Applications*, chapter 10.

Each fit begins with at least one warm-up update. Thereafter the whole fix is edited when its squared whitened residual exceeds the dimension-specific threshold. The approximate 99.73% chi-square limits are 9.00, 11.83, 14.16 and 20.06 for one, two, three and six components. This screens prefit residuals. Edited fixes can return on any later iteration. Set `warmup:`, override `thresholds:` with a map by dimension, or set `editing: false`. Custom dimensions require a threshold when editing is enabled.

Convergence requires a stable accepted set and a small dimensionless correction, measured as the RMS of the correction in information-factor coordinates (default `tolerance: 0.001`). If `normalized_correction` plateaus or oscillates while the accepted set stays stable, compare the integration error with the formal precision of the data. Tighten the integrator and try a smaller maximum step. On the synthetic one-day, ten-second full-force arc, a 30 s cap with `rel: 1.0e-14, abs_position_km: 1.0e-8, abs_velocity_km_s: 1.0e-11` reached the default correction tolerance in two updates. Tightening the three tolerances alone did not resolve the plateau. Corrections below one formal sigma can jitter at the integration floor. These cost increases leave the estimate available at the update limit. The default update limit is ten. Two consecutive prior-inclusive cost increases on the same accepted set, each following an update whose normalized correction was at least one, produce `{:error, {:diverged, history}}`. A full Gauss–Newton step can also leave the domain of a force model and return its typed error. Configure these bounds with `max_iterations:` and `divergence_limit:`. Estimates, residuals, covariance and correlation describe the same final evaluation. Formal covariance assumes the supplied noise scale and dynamics model. It includes parameter cross-covariances and is not rescaled by the empirical residual RMS.

`Result.parameter_order` names the columns after the six Cartesian components. `mapped_covariances` contains joint covariance at the requested epochs, using the state transition matrix and force sensitivities with constant parameter dynamics. `Result.map_covariance/2` also accepts six supplied transition rows. Residual records retain input indices, ids, tags, original axes and units. Batch records whiten residuals with measurement covariance R. Their whitened RMS is distinct from the sequential filter’s innovation RMS, which uses S = HPHᵀ + R. Whitened residuals use Cholesky ordering. Per-component summary statistics cover accepted measurements, grouped by type, frame and units. History reports cost, WRMS, normalized correction and measurement counts. Enable `profile: true` for microsecond stage timings.

## Independent spacecraft

Prepare immutable gravity fields, ephemerides and weather tables once. Independent fits can share these inputs. Choose concurrency for the host and bound memory by consuming results as they complete in input order.

```elixir
Task.async_stream(arcs, fn {scenario, fixes} ->
  Orbital.Estimation.estimate(scenario, shared_forces, fixes)
end, max_concurrency: workers, ordered: true, timeout: :infinity)
```

Run `tools/test --jobs 1 orbital_estimation` at the repository root. The offline tests cover correlated noise, a fixed prior, mixed frames, outlier restoration, force and measurement parameters, Monte Carlo covariance consistency and the [independent Orekit fit](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_batch_pv/README.md). The [benchmark](../orbital_bench/dev/estimation.exs) also regenerates the synthetic full-force truth fixture from a degree-70 field, NRLMSISE-00, Sun/Moon ephemerides and cannonball SRP.

## Sequential estimation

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

**Estimates and innovations.** Nodes include the initial epoch, declared measurement epochs and requested `output_epochs`. Each contains the post-update physical vector and its authoritative lower-triangular covariance factor. Use `Orbital.Estimation.Filter.Result.covariance(node, :filtered)` or `:smoothed` to expand a dense covariance on demand. Row *i* of `covariance_factor` contains its first *i* entries, counting from one. Compute directional variance as ‖hL‖² using this factor. Dense binary64 covariance can lose a tightly constrained direction when the largest variance exceeds it by sixteen orders of magnitude. The top-level state, parameters and covariance describe the final filtered estimate. With `smoother: true`, the backward RTS pass adds `smoothed` and `smoothed_factor` to each node. Use `history: false` for a single final node and aggregate statistics. This mode omits observation records and requires smoothing to be off.

Observations are processed at the latest epoch they require. Ties follow input order, with each nonlinear model evaluated at the current corrected state. Each record carries its input index and original time tag, frame and units. `raw` is observed minus predicted with the model’s angular or range wrap, `innovation_covariance` is S in the measurement’s original axes, and `whitened` is the innovation solved against S’s Cholesky factor. The squared norm is NIS. Editing gates the entire observation on NIS before committing its update, using the dimension-specific `thresholds` from batch estimation. `postfit` uses the state immediately after that observation and `smoothed` uses all accepted observations. Disabled, geometrically invalid and edited observations retain their status. Integrated range rates retain a correlated copy of each required earlier state until its last use. This supports overlapping counts and measurements inside a count interval. Smoothing an enabled multi-epoch observation returns `{:error, :multi_epoch_smoothing_unsupported}`. Supply a maneuver-free scenario for each filter arc.

**Propagation and noise.** The default `relinearize: {:deviation, 0.01, 1.0e-5}` propagates a nominal variational trajectory over up to 64 upcoming epochs. State and constant-parameter deviations map through the local transition and sensitivity columns. The reference restarts at a window boundary or when the correction exceeds the position or velocity norm threshold. `:every_update` uses classical EKF propagation, restarting from the corrected state. `:never` keeps the original nominal trajectory across windows. The filter defaults to DOP853 with a 30 s maximum step, relative tolerance 1e-13 and absolute tolerances of 1e-10 km and 1e-13 km/s. `integrator:` overrides these settings.

With nil process noise and constant parameters, prediction transports the prior factor through the STM alone. SNC treats each acceleration as continuous white noise with PSD in km²/s³. Integrating acceleration for velocity and integrating (Δt − t) times acceleration for position gives the drift covariance blocks Qrr = DΔt³/3, Qrv = DΔt²/2 and Qvv = DΔt. D is the inertial spectral-density matrix. For `:ric`, the radial, in-track and cross-track axes rotate into inertial coordinates at each subinterval midpoint. The filter transports independent noise factors through subsequent subinterval STMs. The drift formula is exact for rectilinear motion and approximate under orbital forces. Over a twelve-hour GEO gap the largest covariance difference, normalized by component sigmas against a 15 s reference, fell from 6.38e-4 with 600 s subintervals to 5.98e-6 with the default `noise_step_s: 60`.

A parameter random walk takes its PSD in native units squared per second, including for station biases. Its mean remains constant during prediction. With starting injection column e and propagated column c, the subinterval approximates the response by linear interpolation. Integrating the outer product gives qΔt times the sum of mmᵀ and (c−e)(c−e)ᵀ/12, where m = (c+e)/2. This retains orbit–parameter cross terms and gives exactly qΔt for a bias variance.

**Numerical evidence.** Prediction, observation updates and smoothing use orthogonal triangularization of covariance factors. On GEO after a 12 h gap and a 1 mm range observation, the dense Joseph update matched the reference entries within 8.1e-15 in normalized units, yet a subsequent range failed on the fourth observation along the same line of sight. The square-root filter continued through all four and reproduced the analytic range-direction variance of 2.5e-13 km². After the first update its smallest covariance eigenvalue, computed from the singular values of the factor, was 9.86e-13. Expanding the covariance first gave a numerical eigenvalue of −4.41e-11. In LEO with a 10 km prior and 1 cm position fixes, the corresponding smallest eigenvalue was 1.00e-10. Subtractive, Joseph and square-root updates had normalized entry errors of 1.60e-4, 2.6e-16 and 7.9e-10 respectively. [NASA Navigation Filter Best Practices, chapter 8](https://ntrs.nasa.gov/citations/20250002787) · [Kaminski, Bryson & Schmidt, square-root filtering](https://doi.org/10.1109/TAC.1971.1099816)

In 1,000 fixed-seed trials per regime, the mean terminal NEES was 5.821 for LEO GNSS and 6.016 for GEO range. Fixed-epoch NIS means were 6.069 and 0.958 respectively. The tests use one sample per independent run for each statistic. The rectilinear smoother agrees with the correlated batch posterior to roundoff. On nonlinear LEO PV with estimated Cd and GEO station data with a range bias, the smoothed initial estimates differed from batch by at most 0.00143 and 3.1e-9 posterior sigma respectively. On full-force synthetic truth with reduced J2 and exponential-drag filter dynamics, all 183 position components lay within their three-sigma envelopes. [Pinned Orekit KalmanEstimator and RTS references](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_sequential/README.md)

An unscented variant would share observation preparation, noise and result records. It would also need model-aware means and differences for periodic angles and ambiguous ranges, and state-only propagation for the sigma points.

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

A six-component measurement update took 42, 74, 113 and 168 µs for state dimensions 6, 9, 12 and 15. For a ten-second full-force interval, 13 separate state-only propagations took 28.2 ms versus 6.12 ms for one six-state variational propagation. The independent-filter benchmark processed 64 ten-minute arcs in 2.01 s, 0.527 s and 0.432 s at one, four and eight schedulers.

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
