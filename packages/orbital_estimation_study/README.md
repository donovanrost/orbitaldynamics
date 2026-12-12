# Orbital estimation studies

Run an orbit determination manifest through the studies CLI. From this package:

```sh
mix orbital.studies.run --manifest test/fixtures/manifest.json --output /private/tmp/od/solution.json --format json
```

The [example manifest](test/fixtures/manifest.json) fits GNSS position and
velocity in an Earth-centered inertial frame. Set `force_profile` to
`two_body` or `j2`. Set `method` to `batch`, `filter` or `filter_smoothed`.
The `estimator` object accepts batch prior mean and covariance, thresholds
by measurement dimension, editing and convergence options. A filter requires
an initial joint `covariance`; `process_noise` takes an inertial or RIC frame
and three white-acceleration power spectral densities. Use `reporting_epochs`
for additional covariance outputs and `history: true` for a filter node file.
Set `estimator.filter` to `unscented` for the UKF or its smoother. The default
is `extended`. Set `estimator.sigma_points` to an object with optional numeric
`alpha`, `beta` and `kappa` settings. Filter products record the selected kind.

Each file in `measurements` requires a path, format and lowercase SHA-256 of
its exact bytes. Relative paths resolve from the manifest directory. The
GNSS JSON format uses a `fixes` list. Every fix specifies epoch (seconds since
J2000 and scale), frame, component units and values, and either a full covariance
or one positive sigma per component. Optional keys are `id`, `track_id` and
`enabled`. The TDM format uses the existing calibrated station measurement
adapter. Supply `spacecraft`, `stations` keyed by participant with latitude
and longitude in degrees, and `noise` keyed by observable in native input
units. Two-way data also require `scaling` of `half` or `round_trip`.
Station and terrestrial GNSS inputs require an explicit `earth_orientation`. Supply a pinned `{path, sha256, format}` using `finals2000a` or `eop_c04`, or select `"nominal_zero"` explicitly for a synthetic run. Each imported
segment receives its file digest and segment index as a track identity.

The output path contains the solution. Its references identify the adjacent
residual and optional history JSON files by digest. The OPM KVN, OPM XML and
Markdown report use the solution digest as their filename stem. The solution
publishes last. The package registers its manifest handler under
`:study_manifest_kinds`. Library callers can invoke
`Orbital.Studies.Manifest.Kind.dispatch(path, output: output)`.
To run a propagation from a solution, call
`Orbital.EstimationStudy.seed(study, path, solution_digest)` on a single-scenario
study, then pass the returned study to `Orbital.Studies.Runner.run/2`.
The seed digest travels in study metadata.

Run `tools/test --jobs 1 orbital_estimation_study` from the repository root.

To propagate the fitted covariance, call `seed(study, path, digest, covariance: config)`.
Set `forces:` in the configuration to the numerical propagation force sequence for the
new study, with force selectors aligned to the fitted coefficients. The adapter preserves
the Cartesian marginal and supported force axes when dropping measurement biases. The
default integrator retains DOP853 dense output. Set `margin_sigmas:` to a positive
multiplier to include timing margins in requested study event products.
