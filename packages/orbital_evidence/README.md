# orbital_evidence

Namespace `Orbital.Evidence`.

Dev/test-only evidence for the workspace (dependents use `only: [:dev, :test]`): curated reference-fixture expected values, a generic observation extractor driven by per-contract JSON declarations, frozen Orekit external-truth checks and the test-suite profiling formatter and shard task.

## Main modules

- `Orbital.Evidence.ReferenceFixtures`, `ReferenceFixtureReport`, `ReferenceFixtureVerification`
- `Orbital.Evidence.Observations`
- `Orbital.Evidence.ExternalTruth`, `EventSearchCheck`, `AccessTimingContract`
- `mix orbital.test.shard`, `Orbital.Evidence.TestSuite.ProfileFormatter`

## Workspace dependencies

`orbital_artifact`, `orbital_astro`, `orbital_events`, `orbital_foundation`, `orbital_mission_analysis`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_evidence
cd packages/orbital_evidence && mix test
```

## Reference trajectories

`Orbital.Evidence.TrajectoryComparison.compare/6` compares independent and observed rows on
the same ordered epoch grid. Supply both series' frame, time scale, epoch origin and SI units,
the actual run parameters, and a constant tolerance policy. An aligned comparison returns a
case summary even when a bound is exceeded. Check its status. Missing or misaligned samples
return an error. Inertial cases can request absolute RIC position residuals with `ric: true`.

Two offline runners produce registered trajectory comparison artifacts.
`ExternalTruth.OrekitJ2DragEnvelope.trajectory_comparison/0` covers the eight matched drag
cases under the v1 constant policy. `ExternalTruth.ItrfMissionBaseline.verify/0` emits v2 for a physical Earth-fixed mission
baseline. Both modules live under `Orbital.Evidence`. The
[physical fixture](priv/validation/external_truth/orekit_13_1_7_itrf_eop_mission_baseline/README.md)
documents regeneration, error budgets and the zero-EOP sensitivity check.

## Model validation report

From `packages/orbital_dynamics`, run `MIX_ENV=test mix orbital.evidence.validation_report`
to load every workspace model provider and regenerate the [model index](../../docs/model_validation_report.md)
and its linked JSON. The generator runs the pinned Orekit comparisons offline and reads the
model checks from the curated fixture rollup. Trajectory and curated sources embed one copy of their artifact
and its canonical JSON SHA-256. The scalar access/eclipse source carries grouped check counts,
maximum errors and tolerances plus the SHA-256 of the full native verifier output. Case associations list all participating models for composite
comparisons. Declared levels come from the registry. An observed failure or a validated claim
without a passing external comparison fails the report.

For a v2 comparison pass `version: 2` to `compare/6`. A linear policy supplies an explicit
origin in seconds and a floor and rate with units for each bounded quantity. The comparison
retains the raw peak and epoch as well as the limiting residual, epoch, bound and ratio.
An exact match at zero bound has ratio zero. A nonzero error at zero bound fails and has a
null ratio. Diagnostic quantities have null limiting fields.
