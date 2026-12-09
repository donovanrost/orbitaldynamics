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

Two offline runners produce the registered `reference_trajectory_comparison.v1` artifact.
`ExternalTruth.OrekitJ2DragEnvelope.trajectory_comparison/0` covers the eight matched drag
cases. `ExternalTruth.ItrfMissionBaseline.verify/0` covers a physical Earth-fixed mission
baseline. Both modules live under `Orbital.Evidence`. The
[physical fixture](priv/validation/external_truth/orekit_13_1_7_itrf_eop_mission_baseline/README.md)
documents regeneration, error budgets and the zero-EOP sensitivity check.
