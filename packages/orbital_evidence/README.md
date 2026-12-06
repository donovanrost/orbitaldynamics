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
