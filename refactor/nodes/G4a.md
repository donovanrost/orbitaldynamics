# G4a Thin the top package
Status: DONE
## What changed
- `OrbitalDynamics` facade: 2516 -> 279 lines. Kept: `validate_artifact/2`, `schema_validation_report/2`, `artifact_contracts/0`, `artifact_json_schema/1`, `artifact_json_schema_bundle/0`, `capability_catalog/0`, `capability_catalog_artifact/0`, `run_study/2`. Removed 267 public function names (426 name/arity pairs). `refactor/scripts/G4a/facade_split.exs` does the split (original saved as `orbital_dynamics.original.ex.txt`).
- G4b handoff: `refactor/analysis/G4a_facade_removed.exs` (288 `{fun, arity} => {Module, fun, arity}`, pure delegations, verified exported) and `G4a_facade_removed_nondirect.exs` (138, original source). Temporary shim `OrbitalDynamics.FacadeCompat` in `packages/orbital_dynamics/test/support/facade_compat.ex`; 246 test files rewritten to it (`rewrite_test_callers.py`). Docs retargeted (`retarget_docs.exs`, 50 md files).
- Mix tasks (DEC-G4a-2): bench `orbital.bench.propagation[.report]`, `orbital.bench.study[.report]`; studies `orbital.studies.run|demo`; replanning `orbital.replanning.lint|run`. Stay: schema.export, schema.lint, manifest.schema.export, manifest.reference, capabilities. Oracle jobs, oracle README, docs updated.
- Moved (module names unchanged, renames recorded): Benchmark.*, OperationalScale + 9 tests to orbital_bench (own ArtifactCatalog, mix.lock, exla optional, deps astro/studies/propagators_nx/foundation/artifact); StudyManifest FieldReference/Spec/Checks to orbital_studies (catalogued there); DynamicsExtension to orbital_campaign (registered in its mix.exs). Layers updated in dynamics, bench, studies, replanning.
- Remaining in `packages/orbital_dynamics/lib`: 26 files, 5089 lines (see DEC-G4a-4). Pruned deps: campaign_evidence, lineage. Bench is `only: [:dev, :test]` in dynamics; mission_reference widened to match.
## Gate
`tools/gate orbital_artifact`: PASS, 113 steps (includes orbital_dynamics and the packages check).
## Targeted tests
- orbital_bench: 46 passed (moved benchmark, operational scale, 3 task tests; one facade-equality assertion replaced by a direct `OperationalScale.compare_benchmark_trend` shape check). orbital_studies: 14 passed (run/demo task tests, with a test-only validating extension).
- orbital_dynamics subset (capabilities, schema export, study runner/test/result artifact, c5a equivalence, validation, benchmark dir, campaign lint/run tasks, schema/manifest/capabilities tasks, activity, policy, readiness): 487 run, 1 failed then fixed, see BUG-G4a-1 (capabilities test now also accepts FacadeCompat).
## Oracle
`tools/oracle check`: one diff, `study_results/campaign_request_lint_v1.json` `lint_task` text (declared in oracle_expected.md). First run showed study_benchmark contracts missing; fixed by DEC-G4a-5.
## Out-of-scope edits
- `tools/orbital_oracle/mix.exs` (bench dep); `lint_task` strings in campaign `request_io.ex`, evidence `campaign_planning.json` and checked-in study_results; capabilities test clause.
## Bugs logged
BUG-G4a-1.
## Decisions logged
DEC-G4a-1 .. DEC-G4a-5.
## Follow-ups / notes for downstream nodes
- G4b1/2/3: retarget FacadeCompat callers with the two analysis files, then delete the shim and its `capabilities_test` clause. `benchmark/study/report_test` and `validation/benchmark_fixture_test` stay in dynamics until the fixtures move. Campaign task tests (`orbital_dynamics.campaign.*_test`) stay (need `studies/*.json`); G4b3 moves them.
- C6u2 left: contracts campaign_artifact_validation, campaign_plan_spec, campaign_repair_spec, campaign_strategy_spec, strategy_recommendation_spec, and CentralCatalog's four aggregator entries.
- Fresh checkouts need `mix deps.get` in packages/orbital_bench (new mix.lock). The workbench must list orbital_bench itself if it needs study_benchmark.
- `optimizer.public_facades` and one astro validation-record string still cite removed facade names (DEC-G4a-1).
