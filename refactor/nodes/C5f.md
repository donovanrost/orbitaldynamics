# C5f Spec migration: campaign plan / strategy / branch / objective / quality-gate artifacts
Status: DONE with bridges (12 of 12 spec-backed; all bridged; BUG-INT-1 fixed).

## What changed
All 12 artifacts are `Orbital.Artifact.Spec` modules under `packages/orbital_dynamics/lib/orbital_dynamics/contracts/<name>_spec/` (contracts layer, because the bridges are upward calls from the campaign layer: DEC-C5f-1), namespace `OrbitalDynamics.CampaignPlanner.*`, registered in `Contracts.CentralCatalog`. The five registry modules that held them (`CampaignRegistryContracts`, `OptimizationRegistryContracts`, `ObjectiveAnalysisRegistryContracts`, `LintRegistryContracts`, `QualityGateRegistryContracts`) are deleted. Fragments identical across the 12 roots are one module each in `contracts/campaign_spec_fragments/` (`OrbitalDynamics.CampaignPlanner.SpecFragments.*`, 15 modules). Scripts: `refactor/scripts/C5f/` (`generate.sh`, `dedupe.py`, `bridges.py`, `cut_registries.py`, `record_snapshot.exs`, `record_all.sh`).

| artifact | spec module (dir under `contracts/`) | bridged? | lines removed from old validators | old modules deleted | equivalence |
|---|---|---|---|---|---|
| branch_comparison_report.v1 | `CampaignPlanner.BranchComparisonReportSpec` (`branch_comparison_report_spec/`) | yes, semantic-only `validate_semantics` (counts, row replay, rows via `BranchComparisonRowContracts`) | 63 (`BranchComparisonReportContracts`: type/const/stable-id/model-limit checks) + registry clause | `BranchComparisonReportJsonSchema`, optimization registry module | 0 unexpected |
| campaign_plan_search_trace.v1 | `CampaignPlanner.PlanSearchTraceSpec` (`campaign_plan_search_trace_spec/`) | yes, `validate_trace(..., [])` (replay invariants, 2.1K lines kept) | 0 (the trace validator is replay logic; its primitive prelude is entangled with `validate_plan`, left for C6) | registry clause | 0 unexpected (`path_mismatch` allowed, DEC-C5f-5) |
| campaign_repair.v2 | `CampaignPlanner.CampaignRepairSpec` (`campaign_repair_spec/`) | yes, `validate_repair` | 37 (entry required/type/enum/stable-id prelude) + `required_fields` plumbing | registry clause, `CampaignArtifactValidation.validate_*_artifact` entry points | 0 unexpected (16,872 corpus entries) |
| campaign_request_lint.v1 | `CampaignPlanner.RequestLintSpec` | yes, semantic-only (error_count, status) | 80 (`LintContracts`: types, enums, request/source_plan refs, sha256) | `LintReportJsonSchema`, `LintReportPropertyDispatch`, lint registry module, `SchemaOperationsValidation.validate/4` | 0 unexpected |
| campaign_strategy.v3 | `CampaignPlanner.CampaignStrategySpec` | yes, `validate_strategy` (3.9K-line produced-surface replay kept) | 15 (entry prelude) | `CampaignStrategyJsonSchema`, strategy dispatch/router clauses | 0 unexpected (1 base artifact, 800 mutations, DEC-C5f-4) |
| constraint_report.v1 | `CampaignPlanner.ConstraintReportSpec` | yes, semantic-only (model-dependent limits, counts) | 49 (all field and row checks) | optimization registry module | 0 unexpected (`missing_in_new` allowed for corpus labels of the relaxed fields, in the test) |
| objective_satisfaction_report.v1 | `CampaignPlanner.ObjectiveSatisfactionReportSpec` | yes, semantic-only (row counts) | ~100 of 193 in `CampaignObjectiveReportContracts` | `ObjectiveReportPropertyDispatch`, objective registry module | 0 unexpected |
| objective_tradeoff_report.v1 | `CampaignPlanner.ObjectiveTradeoffReportSpec` | yes, semantic-only (counts, stable ids of activity_ids) | (same file) | (same) | 0 unexpected |
| optimizer_contract.v1 | `CampaignPlanner.OptimizerContractSpec` | yes, semantic-only (`validate_counts`) | 37 | `OptimizerContractJsonSchema` | 0 unexpected |
| quality_gate_report.v1 | `CampaignPlanner.QualityGateReportSpec` | yes (`OperationalReadinessValidation.validate_quality_gate_report`, full; shared with C5g's quality-gate summaries) | 0 (kept: the validator is shared with the summary validators and embedded copies) | quality gate registry module, its `validate_artifact_contract` clause | 0 unexpected |
| score_term_report.v1 | `CampaignPlanner.ScoreTermReportSpec` | yes, semantic-only (counts, keys) | (in `CampaignObjectiveReportContracts`) | (same) | 0 unexpected |
| strategy_branch.v1 | `CampaignPlanner.StrategyBranchSpec` | yes, `validate_branch` | 24 (`validate_branch_artifact` entry) | strategy dispatch/router clauses | 0 unexpected |

Totals (my commits only): 2,441 lines removed, 89 added in non-spec lib files (`git log --no-merges --grep '^\[C5f\]' --numstat`). Schema-side deletions: `validation_property_router`, `operational_property_router` (emptied), `lint_report_property_dispatch`, `planning_analysis_property_dispatch`, `strategy_artifact_property_dispatch`, `objective_report_property_dispatch`, `quality_gate_report_property_dispatch`, and the router clauses of the 12 names in `json_schema_property_router`, `strategy_planning_property_router`, `campaign_artifact_property_router`.

campaign_plan.v1 (C2 pilot, not in the C5f rows): its bridge is unchanged; it nests 5 of my reports as `$defs` and picks up their schema fixes.

## BUG-INT-1 (fixed)
`campaign_repair_strategy_contracts_test.exs` failed because the converter copied a schema-only `const "planned_activity.v1"` on `cadence_import.schema_contract` into every spec embedding a planned activity; contact activities carry `proposed_contact.v1` there and no old validator ever enforced it. Removed from the five specs (planned_activity, plan_delta `planned`, campaign_repair `activities`/`planned`, timeline_activity_state); schema files regenerated (DEC-C5f-3, `oracle_expected.md`). BUGS.md marked fixed.

## Gate
`tools/gate orbital_planning orbital_dynamics` PASS (13 steps; includes orbital_studies).

## Targeted tests
- `test/orbital_dynamics/artifact_spec/campaign_equivalence_test.exs` (new, 36 tests: schema file equality, catalogue resolves to the spec, validator vs the snapshots in `test/fixtures/equivalence/*.json` recorded from the old validators before anything was deleted). Repair and strategy validator tests are tagged `slow` (~30 min each): `mix test --exclude slow:true` runs 34; the two slow ones were run separately with `--only slow:true`: 2/2 pass (29 min).
- `test/orbital_dynamics/{schema,campaign_planner,artifact_spec}`, `test/mix`, golden/schema_export/capabilities/cadence_import/operational_readiness/optimizer/timeline/validation tests: 3751 of 3759 pass. The 8 failures were all absent from my changes: BUG-INT-2 (timeline wording), BUG-PRE-2 golden, validation reference fixture count 210 vs 211 (3 tests), level5 contract count 129 vs 128, schema lint "fresh" report, plus `CampaignContactIntentsTest` / `CampaignRepairSourceContactIntentHandoffContractsTest` (the `candidate_refresh_spec` contact_intents `approval_status` enum and the `campaign_plan_spec` `assumptions.downlink_rate_mb_s` number: C2/C5e specs I did not touch; they appeared with the C5c2/D3a merges). Validation evidence (x2), timeline, golden, level5 and schema lint also fail on the integration tip (checked on a scratch checkout at f5a98e0ae; `ValidationTest` has the same fixture-count cause).
- `orbital_planning`: 78/78.
- Tests edited (DEC-C5f-5): `strategy_recommendation_eligibility_test.exs`, `strategy_model_governance_pressure_test.exs` (message wording), `campaign_strategy_produced_surface_contracts_test.exs`, `campaign_repair_replacement_ranking_contracts_test.exs` (cascade).

## Oracle
`tools/oracle check`: 15 schema files differ (the 12 artifacts' schemas, `campaign_plan.v1`, `candidate_rejection_report.v1` `$defs`, plan_delta/planned_activity/timeline_activity_state const removal, the bundle), all declared in `oracle_expected.md` (C5f entry). No study-result or runtime diffs. `contract_closure.py` exits 0.

## Out-of-scope edits
- `packages/orbital_planning/lib/orbital_dynamics/activity_template_catalog.ex`: `resolve_activity_template/1` validated through the deleted `__MODULE__.Contract` (BUG-C5f-1, from C5b; the `rescue` in `Contract.run/4` hid it). Now `Catalog.validate(template, contract: "activity_template.v1")`.
- `planned_activity_spec.ex` and `timeline/activity_state_spec/planned_activity.ex` (orbital_planning): the BUG-INT-1 const.
- `schema_operations_validation.ex`, `operational_readiness_validation.ex`, `decision_support_validation.ex`: dropped registry-module plumbing (required fields come from the catalogue).

## Bugs logged
BUG-INT-1 fixed; BUG-C5f-1 fixed.

## Decisions logged
DEC-C5f-1 .. DEC-C5f-5.

## Follow-ups / notes for C6 and C6u
- Not done: `contract("x.v1")` fields for embedded reports in campaign_repair/strategy (DEC-C5f-2). The engine treats a nested contract's semantic issues as primitive, which suppresses the parent's replay/handoff checks that about 150 tests assert. C6u needs either an engine option that runs the parent's `semantic_checks` after a nested-contract failure, or the handoff checks turned into nested specs. After that the `validate_optional_*` callbacks in `CampaignArtifactValidation` (repair ~80, strategy 3, plan ~25) can go. `CampaignDecisionSupportValidation` already routes through `Catalog.validate_embedded`.
- Not pruned: `CampaignPlanSearchContracts` (2.1K, replay invariants plus a primitive prelude of about 30 lines), `CampaignStrategyProducedSurfaceContracts` (3.9K, replay invariants; kept as semantic checks), `StrategyBranchContracts`, `BranchComparisonRowContracts`, `QualityGateReportContracts` (shared with `OperationalReadinessValidation` embedders). Their primitive checks run after the derived ones and are redundant, not wrong.
- Shared schema pieces left: `StrategyBranchJsonSchema`, `CampaignPlanSearchTraceJsonSchema`, `ObjectiveReportJsonSchema`, the strategy/ranked-timeline providers in `schema.ex` (used by campaign_plan and other artifacts), `CampaignPlanJsonSchema`; `FieldTypeHints` untouched; `required_fields/2` helper in `CampaignArtifactValidation` (plan_delta/proposed_contact/recommendation entries).
- Over-strict derived fields found and relaxed (DEC-C5f-3): this converter reads the exported schema, which was often stricter than the producers; each fix came from a failing real-artifact test. Expect the same in C5g-style conversions; run the broad `campaign_planner` test directory before declaring a spec done.
- `candidate_refresh_spec/source_reports.schema.json` (1.2 MB) is now shared by `campaign_repair_spec` (D2a/D2b replacement still pending).
- Fixture size: `campaign_repair.v2.json` snapshot is 4.7 MB (16,872 entries).
- The campaign_plan spec still duplicates fragments that now exist in `campaign_spec_fragments/`.
