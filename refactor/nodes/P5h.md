# P5h Top-package data, test-support names, cadence spec placement
Status: DONE (item 1 partly: see "Follow-ups")
## What changed
1. Data below the top package (DEC-P5h-1, `refactor/scripts/P5h/move_lib.sh`):
   - `schema_validation_report.v1`, `schema_validation_batch_report.v1`, `schema_migration_report.v1` and their builders -> `Orbital.Assurance.Validation.Schema{ValidationReportSpec,ValidationBatchReportSpec,MigrationReportSpec,Report,MigrationReport}`, registered in `Orbital.Assurance.ArtifactCatalog`.
   - `capability_catalog.v1` -> `Orbital.Artifact.CapabilityCatalogSpec` (new `Orbital.Artifact.ArtifactCatalog`).
   - `IdentityScopes` -> `Orbital.Campaign.IdentityScopes` (ordered data; see DEC-P5h-1 for why it is not registry-collected).
   - `OrbitalDynamics.SpecCatalog` deleted; the top package registers no catalogue. `OrbitalDynamics.Schema`/`Validation` keep their functions and delegate.
   - Exported schemas unchanged: the golden export tests (derived JSON Schema vs `schemas/`) pass in orbital_dynamics and the oracle is identical.
   - Tests moved (`refactor/scripts/P5h/{classify,move}.py`, copies of the P5a scripts with the 4 contract owners updated in `refactor/analysis/P5h_contract_owners.tsv`): 13 files. orbital_replanning 10 (`campaign_planner/strategy_branch_generated_candidate_refresh`, `strategy_mission_state_validation_pressure`, `strategy_schema_validation_source_report`, `handoff_manifest`, `operator_review/candidate_refresh_schema_validation`, `operator_review/schema_validation`, `schema/campaign_repair_schema_validation_batch_source_contracts`, `schema/campaign_repair_schema_validation_source_contracts`, `schema/candidate_refresh_resource_provenance_contracts`, `schema/operational_contracts`), orbital_campaign 2 (`candidate_refresh/schema_validation_container_replay_summary`, `schema_validation_replay_summary`), orbital_bench 1 (`artifact_spec/c5a_equivalence`) plus its 8 equivalence recordings. The classifier also moved `validation/planning_input_fixture_test` to campaign; it fails there (its fixture lists the whole registry), so it was moved back (classification updated). orbital_dynamics now has 63 test files.
2. Test-support rename (DEC-P5h-2): 46 modules `OrbitalDynamics.Validation.*` in 10 lower packages -> `Orbital.<Pkg>.Validation.*` (`refactor/renames/p5h_test_support.exs`, `mix orbital.rename`), files moved to `test/support/orbital/<pkg>/validation/` (`move_support_paths.py`). The dynamics-owned supports keep `OrbitalDynamics.Validation.*`.
3. `scheduler_handoff_manifest.v2` (DEC-P5h-3): spec, manifest checks/contracts and `rows.schema.json` moved from orbital_replanning to orbital_review (`Orbital.Review.HandoffManifest.ManifestSpec*`, new `Orbital.Review.ArtifactCatalog`). Per-row content checks that need campaign/replanning contracts are contributed via the new `Orbital.Review.HandoffManifest.RowCheck` behaviour and the `:handoff_row_checks` app-env key (`Orbital.Replanning.HandoffManifest.RowChecks`). orbital_cadence now has 3 new tests (contract registered by review, happy-path dry-run through an echo adapter incl. determinism, typed error for an invalid manifest): 6 total.
4. `grep -rn "OrbitalDynamics\." packages/*/lib packages/*/test` outside orbital_dynamics: remaining hits are intentional: two test modules named after the `orbital_dynamics.campaign.{run,lint}` mix tasks (orbital_replanning), one negative-fixture string in `campaign_strategy_produced_surface_contracts_test`, three recorded JSON fixtures (orbital_assurance, orbital_orbit_data, orbital_studies).
## Gate
`tools/gate orbital_artifact`: PASS (117 steps), after `rm -rf packages/*/_build/*/lib/orbital_*`; `mix orbital.packages --strict`: OK.
## Targeted tests
Full suites: artifact 94, assurance 11, cadence 6, review 101, contacts 72, governance 25, link 8, optimization 34, resources 51, studies 65, timeline 84, bench 176, campaign 918 (one failure = the planning_input test, moved back), replanning 3997: all passed. orbital_dynamics 686 passed, 3 failed, 2 excluded: the 3 are `DistributedStudyRunnerTest` (`Node.connect` to the peer returns false in this environment, unrelated to the change); the validation directory (41) re-run after the move-back passed.
## Oracle
`tools/oracle check`: identical to integration (399 files, 32 jobs, 0 errors). Nothing declared.
## Out-of-scope edits
- review/replanning `layers.exs`, review `mix.exs` env (catalogue), replanning `mix.exs` env (row checks).
## Bugs logged
None.
## Decisions logged
DEC-P5h-1 .. DEC-P5h-3.
## Follow-ups / notes for downstream nodes
- About 20 tests stay in the top package only because they call the `OrbitalDynamics.Validation` facade (`model_acceptance_report`, `safety_case_summary`, `schema_migration_report`, `backend_acceptance_*`, `dependency_policy`). Pushing those builders down (assurance: model acceptance/safety case/migration with their vocabulary; astro: backend policy; the `implementation_name` context is `ImplementationKey` in astro) and leaving the facade delegating would free them.
- Golden export tests (derived schema vs `schemas/`) stay because `Orbital.Artifact.JsonExport.json_schema/2` has no generated-id scopes. A `generated_id_scopes/0` catalogue callback with an explicit order key would remove `Orbital.Campaign.IdentityScopes` and free them.
- A review-only consumer (no replanning loaded) validates manifest rows for authority boundary and declared shape only; the full row checks need a package that registers `:handoff_row_checks`.
