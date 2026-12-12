# Orbital Estimation

Fit an initial Cartesian orbit to onboard GNSS fixes using weighted Gauss–Newton least squares. The scenario supplies the initial guess, spacecraft, central body and forward propagation span. Inputs and returned Cartesian states use km, km/s and explicitly tagged epochs.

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

## Measurement models

Pass a measurement struct implementing `Orbital.Estimation.Measurement`, or `{module, input}`. The prepare callback returns a `%Measurement{}` with observed components, covariance, component units, original epoch and frame, and a list of required epochs converted to the propagation time scale. Its `parameters` map binds measurement parameter identities to initial values. Repeated identities share an estimate.

The evaluate callback receives the prepared record, states indexed by epoch, current parameter values, and an arc lookup function. Return `{:ok, %{predicted: values, state_partials: [{epoch, h}], parameter_partials: %{id => column}}}`. Each Cartesian block has one row per observation component and six columns. Multiple blocks add by the chain rule. A model can return `:residual` to wrap angular differences. The default is observed minus predicted. Return `{:invalid, reason}` for unavailable geometry. The reserved off-grid arc lookup returns `{:error, :unsupported}`.

## Estimation and output

One variational propagation samples the sorted measurement and reporting epochs in each linearization. DOP853 interpolates inside accepted steps. Supply `integrator:` to tune its errors or step cap. Dynamic parameter selectors use the numerical propagator’s indexed syntax, for example `force_parameters: [{:force, 1, :drag_coefficient}]`. The selected force declares the field in its `estimable_parameters` description and implements the variational partials for it. The field must have a finite nominal value on the spacecraft. A field declared by two forces is ambiguous because changing the spacecraft updates both accelerations.

The unknowns are initial position, initial velocity, selected force parameters in caller order and measurement parameters in term order. An optional `prior: %{mean: vector, covariance: matrix}` uses this complete layout. The prior stays at its original mean across iterations. Cholesky triangular solves whiten observation and prior equations. Householder reflections accumulate blocks of 64 whitened rows into a triangular square-root information factor. Givens rotations finish the partial block. This preserves the condition number of the scaled design through orthogonal elimination. Scaling uses prior standard deviations when supplied, otherwise 1 km, 0.001 km/s and one native unit per parameter. See Tapley, Schutz & Born, *Statistical Orbit Determination*, chapters 4–5, Montenbruck & Gill, *Satellite Orbits*, chapters 7–8, Bierman, *Factorization Methods for Discrete Sequential Estimation*, and Vallado, *Fundamentals of Astrodynamics and Applications*, chapter 10.

Each fit begins with at least one warm-up update. Thereafter the whole fix is edited when its squared whitened residual exceeds the dimension-specific threshold. The approximate 99.73% chi-square limits are 9.00, 14.16 and 20.06 for one, three and six components. This screens prefit residuals. Edited fixes can return on any later iteration. Set `warmup:`, override `thresholds:` with a map by dimension, or set `editing: false`. Custom dimensions require a threshold when editing is enabled.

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
