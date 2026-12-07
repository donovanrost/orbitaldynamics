# P5a G4c: test fixture relocation and the last test moves
Status: DONE (the STAY list below is what remains in orbital_dynamics, each with a reason)
## What changed
- Fixtures (DEC-P5a-1): `studies/`, `study_results/`, `schemas/` moved to the new dev-only package `packages/orbital_fixtures` (`Orbital.Fixtures`, its test checks every link and that no package keeps a copy). `packages/orbital_dynamics` and each receiving package hold relative symlinks of those names, so docs, README commands, `tools/oracle`, golden tests and regeneration commands are unchanged.
- Schema helpers (DEC-P5a-2): `Schema.validate_artifact|identity_policy()["stable_id_pattern"]|contract|json_schema` retargeted to `Orbital.Artifact.Catalog` / `StableIdValidation` / new `Orbital.Artifact.JsonExport.json_schema/2` (in `rewrite.py`, applied while moving). Whole-registry, golden-export (`derived schema == schemas/`), `bundle`, `lint_file`, `validation_report`, `capabilities` tests stay (the identity policy and the 4 contracts `schema_validation_report/batch_report/migration_report/capability_catalog` are top-package).
- Inference (DEC-P5a-3): the remaining `SpecCatalog.Inference` rules moved into `Campaign` (candidate_refresh wrapper/bare, proposed_contact), `OrbitData` (accepted_planning_state), `Studies` (result_artifact, execution_report wrapper, manifest_field_reference), `Bench` (study_benchmark) `ArtifactCatalog.infer/2`; `inference.ex` and `SpecCatalog.infer/2` deleted.
- Capability catalogue assertions lifted from 11 package tests into `test/orbital_dynamics/capability_catalog_entries_test.exs` (DEC-P5a-4), so those tests could move.
- Tests moved (scripts `refactor/scripts/P5a/{classify,move,split_capability}.py`, 322 files + 45 support files, `git mv`, modules renamed into `Orbital.<Pkg>.*`, paths per R3): orbital_replanning 253, orbital_campaign 25, orbital_contacts 14, orbital_timeline 7, orbital_studies 5, orbital_governance 4, orbital_astro 4, orbital_orbit_data 3, orbital_resources 3, orbital_bench 2, orbital_optimization 1, orbital_campaign_evidence 1. Support moved to campaign (14), replanning (10), contacts (5), studies, timeline, governance, resources, lineage-free (see `moved.json`); receivers and dynamics list the support dirs in `elixirc_paths(:test)` (transitively) and take `orbital_evidence` (dev-only) as a test dep where the support needs it. `Path.expand(.., __DIR__)` depths and the equivalence recordings (`test/fixtures/equivalence`) moved with their tests.
- orbital_dynamics/test now has 76 test files, all listed in `refactor/analysis/P5a_test_classification.txt` (`STAY(reason)`):
  - top-package modules (facade, `Schema`, `Validation`, `SchemaDocument`/`StudyManifest`, `CapabilityCatalogSpec`, the schema-export/lint/manifest mix tasks, the capability catalogue, `OrbitalDynamics` no-longer-exports checks): ~40 files;
  - tests naming contracts the top package owns (`schema_validation_report.v1`, `..._batch_report.v1`, `schema_migration_report.v1`, `capability_catalog.v1`; the model-acceptance / safety-case / validation-fixture tests): ~25 files;
  - golden export tests (derived JSON Schema vs checked-in `schemas/`, identity policy is top data): c5a/c5b/c5c/pilot/campaign/candidate_refresh/operator_review equivalence tests and `json_schema_export_contracts`, `schema_export`;
  - integration tests spanning packages no single package may depend on: `study_runner`, `study_checkpoint`, `distributed_study_runner` (studies + propagators_nx + mission_reference/campaign), `orbital.study.lint_test` (asserts propagator ids from orbital_propagators_nx);
  - `optimizer_test`, `optimizer_local_search_certificate_test` (read `capability_catalog().planning.optimizer`, assembled in the top package), `resource_state_trace_test` (`refute function_exported?(OrbitalDynamics, ...)`), `cadence_consumer_conformance_test` and a few others carry the individual reason in the classification file.
## Gate
`tools/gate orbital_artifact`: PASS (113 steps) at the end.
## Targeted tests
Full suites after the moves: orbital_astro 106, contacts 63, studies 65, campaign_evidence 169, bench 160, orbital_orbit_data 66, optimization 34, governance 25, resources 51, timeline 84 (all passed); orbital_campaign 878 passed; orbital_replanning 3793 passed (once); then the 12 files moved afterwards were run on their own (campaign 29, replanning 76 passed). orbital_dynamics full suite at the end: 845 passed (slow excluded). `orbital_fixtures`: 3 passed.
## Oracle
`tools/oracle check`: identical to integration (399 files, 32 jobs, 0 errors). Nothing declared in `oracle_expected.md`.
## Out-of-scope edits
- `Orbital.Artifact.JsonExport.json_schema/2` (new, the retarget target of `Schema.json_schema`).
- One test changed: `orbital_orbit_data` `accepted_state_contract_test` "a broken accepted state is invalid" now breaks `snapshot_id` (it used `"id"`, which was only "invalid" because no catalogue inferred the contract). Not weakened: the state is still required to be invalid.
- `packages.exs` (+`orbital_fixtures`), `mix.exs` of the receivers (elixirc_paths, `only: :test` deps).
## Bugs logged
None.
## Decisions logged
DEC-P5a-1 .. DEC-P5a-4.
## Follow-ups / notes for downstream nodes
- Support modules keep the `OrbitalDynamics.Validation.*Fixtures` names in lower packages (DEC-P5a-2); renaming is a mechanical follow-up (P5e or later).
- The `schema_*` contracts and `IdentityScopes` are the reason ~35 tests remain in the top package; moving them to orbital_assurance / orbital_artifact data would free most.
- A fixtures symlink per package is cheap but implicit; a package that reads `study_results/` must add the link (`refactor/scripts/P5a/link_fixtures.sh`).
- `Equivalence` tests recorded with `test/fixtures/equivalence` now live per package.
