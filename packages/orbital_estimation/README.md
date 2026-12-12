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

`Result.parameter_order` names the columns after the six Cartesian components. `mapped_covariances` contains joint covariance at the requested epochs, using the state transition matrix and force sensitivities with constant parameter dynamics. `Result.map_covariance/2` also accepts six supplied transition rows. Residual records retain input indices, ids, tags, original axes and units. Whitened residuals use Cholesky ordering. Per-component summary statistics cover accepted measurements, grouped by type, frame and units. History reports cost, WRMS, normalized correction and measurement counts. Enable `profile: true` for microsecond stage timings.

## Independent spacecraft

Prepare immutable gravity fields, ephemerides and weather tables once. Independent fits can share these inputs. Choose concurrency for the host and bound memory by consuming results as they complete in input order.

```elixir
Task.async_stream(arcs, fn {scenario, fixes} ->
  Orbital.Estimation.estimate(scenario, shared_forces, fixes)
end, max_concurrency: workers, ordered: true, timeout: :infinity)
```

Run `tools/test --jobs 1 orbital_estimation` at the repository root. The offline tests cover correlated noise, a fixed prior, mixed frames, outlier restoration, force and measurement parameters, Monte Carlo covariance consistency and the [independent Orekit fit](../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_batch_pv/README.md). The [benchmark](../orbital_bench/dev/estimation.exs) also regenerates the synthetic full-force truth fixture from a degree-70 field, NRLMSISE-00, Sun/Moon ephemerides and cannonball SRP.
