# E4c assurance package, and delete orbital_core
Status: DONE
## What changed
- New `orbital_assurance` (deps orbital_artifact): `ModelValidation` (+ Capabilities, ResultSetRecords, TolerancePolicy, Registry) from residual core; `Validation.ModelAcceptanceReport`, `SafetyCaseSummary`, `DependencyPolicy` from orbital_dynamics. Pure modules, no domain dependency (xref-clean; compiles with only artifact).
- New behaviour `ModelValidation.Provider`; `Registry` reads `:model_validation_providers` from every loaded app (DEC-E4c-1). Records moved into providers: astro `Propagators.ValidationRecords`, nx `Propagators.NxValidationRecords`, events `Events.ValidationRecords`, orbit_data `OrbitData.ValidationRecords`. Their mix.exs gained the assurance dep and env key.
- `DependencyPolicy.build/1` takes backends as data (DEC-E4c-2). `RuntimeTelemetry` + test moved to orbital_foundation (DEC-E4c-3).
- `packages/orbital_core` deleted; removed from mix.exs (planning, bench, dynamics, workbench), packages.exs, .workspace.exs, root README, workspace tools docs/tests. Workbench `library_version` reads orbital_astro.
- Renames: new `orbital_assurance.exs`; entries added to foundation, astro, events, orbit_data, nx maps. Script: `refactor/scripts/E4c/`.
- New test: assurance registry test (3).
## Gate
`tools/gate orbital_artifact`: PASS, 61 steps.
## Targeted tests
assurance 3 pass; foundation runtime_telemetry 1; nx 14; dynamics validation_test, capabilities, model_acceptance_fixture, safety_case_evidence, benchmark, campaign_environment_validation_reuse pass. Failing: ExternalTruthTest (6), ValidationTest reference-fixture report (BUG-E4c-1, unrelated).
## Oracle
`tools/oracle check`: identical to integration (395 files).
## Out-of-scope edits
Fixed stale `orbital_core` path in campaign_environment_validation_reuse_test (now orbital_astro); workbench version lookup; workspace-tools docs/tests.
## Bugs logged
BUG-E4c-1.
## Decisions logged
DEC-E4c-1 .. DEC-E4c-4.
## Follow-ups / notes for downstream
- Dead doc links to `orbital_core/docs` in orbital_dynamics docs/README remain (already stale).
- Move RuntimeTelemetry to orbital_bench with `Benchmark`.
- ModelAcceptanceReport/SafetyCaseSummary keep private `stringify_keys` copies; fold into `Artifact.Encoding`.
- Workbench not compiled in this node.
