# C7 scripts

One-off tooling that produced the evidence package data. Paths point at a scratch checkout of the
pre-change tree (`orig/`, from `git archive` of the integration tip) that has the old
`Validation.ArtifactObservations` / `ReferenceFixtures` modules.

- `dump_fixtures.exs`: dumps `ReferenceFixtures` groups to `priv/reference_fixtures/*.json`.
- `observations/`: `tr.exs` (AST translator of the old extractors), `gen.exs` (writes one
  `priv/observations/<contract>.json` per contract), `rules.exs` (pressure predicates to data),
  `helpers_gen.exs` + `assemble_ops.exs` + `ops_head.ex` (the operation vocabulary,
  `Orbital.Evidence.Observations.Ops`), `regen.sh`, `extra_keys.json` (observation keys needed
  beyond the fixtures, used by tests), `fixtures_keys.json` (fixture id => contract and keys).
- `repoint_tests.py`: rewrites the orbital_dynamics tests to `Orbital.Evidence`.
