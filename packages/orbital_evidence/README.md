# orbital_evidence

Dev/test-only evidence for the workspace (`only: [:dev, :test]` for dependents).

- `Orbital.Evidence.ReferenceFixtures`: curated expected values (`priv/reference_fixtures/*.json`).
- `Orbital.Evidence.Observations`: generic observation extractor; per-contract declarations are data
  (`priv/observations/<contract>.json`), operations live in `Observations.Ops`.
- `Orbital.Evidence.ExternalTruth`, `EventSearch.*`, `EventSearchCheck`, `AccessTimingContract`: frozen
  Orekit comparisons (`priv/validation`), run by `mix orbital.events.verify`.
- `Orbital.Evidence.TestSuite`: test profiling formatter and `mix orbital.test.shard`.
