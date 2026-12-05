# C5e Spec migration: candidate-refresh / candidate / realized-feedback artifacts
Status: DONE with bridges (all 15 bridged; see below).
## What changed
All 15 artifacts are spec-backed (`Orbital.Artifact.Spec`), registered in `Contracts.CentralCatalog` (DEC-C5e-2). Files: `packages/orbital_dynamics/lib/orbital_dynamics/contracts/<name>_spec/` (module names `OrbitalDynamics.CandidateRefresh.*Spec`, `OrbitalDynamics.CampaignPlanner.*Spec`; in the contracts layer because the bridges are upward dependencies from campaign).

| artifact | spec module | bridged? | old modules deleted | equivalence |
|---|---|---|---|---|
| candidate_activity.v1 | CandidateRefresh.CandidateActivitySpec | yes (CandidateActivityContracts, full) | none (shared ActivityContracts) | 0 unexpected |
| candidate_diff_report.v1 | CandidateRefresh.CandidateDiffReportSpec | yes, semantic-only entry | - | 0 unexpected |
| candidate_diff_row.v1 | CandidateRefresh.CandidateDiffRowSpec | yes, semantic-only | - | 0 |
| candidate_refresh.v1 | CandidateRefresh.CandidateRefreshSpec | yes (CandidateRefreshContracts, no required fields passed) | CandidateRefreshRegistryContracts (field lists kept as CandidateRefreshLineageFields) | 0 |
| candidate_refresh_execution.v1 | CandidateRefresh.CandidateRefreshExecutionSpec | yes (validate_standalone, full) | - | 0 |
| candidate_rejection_report.v1 | CandidateRefresh.CandidateRejectionReportSpec | yes (CandidateRejectionValidation.validate_report, full) | PlanChangeRegistryContracts | 0 |
| freshness_report.v1 | CandidateRefresh.FreshnessReportSpec | yes, semantic-only (`validate_semantics`) | - | 0 |
| invalidated_candidate.v1 | CandidateRefresh.InvalidatedCandidateSpec | yes, semantic-only | - | 0 |
| plan_delta.v1 | CampaignPlanner.PlanDeltaSpec | yes (PlanDeltaContracts, full) | PlanChangeRegistryContracts | 0 |
| realized_activity.v1 | CampaignPlanner.RealizedActivitySpec | yes (full) | RealizedStateRegistryContracts | 0 |
| realized_state_snapshot.v1 | CampaignPlanner.RealizedStateSnapshotSpec | yes (full) | RealizedStateRegistryContracts | 0 |
| refresh_budget_report.v1 | CandidateRefresh.RefreshBudgetReportSpec | yes, semantic-only (`validate_semantics`) | - | 0 |
| refreshed_window.v1 | CandidateRefresh.RefreshedWindowSpec | yes, semantic-only | - | 0 |
| remaining_horizon.v1 | CandidateRefresh.RemainingHorizonSpec | yes, semantic-only | - | 0 |
| source_window_lineage.v1 | CandidateRefresh.SourceWindowLineageSpec | yes, semantic-only | - | 0 |

Equivalence: `test/orbital_dynamics/artifact_spec/candidate_refresh_equivalence_test.exs` (45 tests: schema equals file, catalogue resolves to spec, validator vs recorded snapshots in `test/fixtures/equivalence/*.json`). Snapshots were recorded from the old validators before anything was deleted (`record_snapshot.exs`, whose stale alias I fixed).
## Validator trimming (coordinator request)
Standalone entry points of the eight "semantic-only" artifacts call new `*_semantics` functions holding only cross-field checks (counts, id sets, interval, source-window agreement, change fields). The old full entry points (`validate_optional/3`, `validate/3`, `validate_row/3`...) were NOT trimmed: unconverted campaign-repair validators still embed them (`CampaignArtifactValidation` callbacks) and rely on their primitive checks, so deleting those lines would lose checks. Lines removed from old validators: ~0 (new semantic functions added instead). Removing the full entry points belongs to the node that converts campaign_repair. The seven "full" bridges (candidate_activity, execution, rejection, plan_delta, realized x2, candidate_refresh) still run the whole old validator; trimming them needs the embedders converted first.
## Shared pieces left for C6
Schema side: `CandidateDiffJsonSchema`, `CandidateRefreshReportJsonSchema`, `CandidateActivityJsonSchema` (source_window provider used elsewhere), `RealizedActivityJsonSchema` (schema/1 via provider; property dispatch functions now dead), `CandidateRejectionReportJsonSchema` (property functions dead; model_limits/source/row used by validator and providers), providers `:candidate_diff_row_json_schema`, `:invalidated_candidate_json_schema`, `:realized_activity_json_schema`, `:plan_delta_json_schema`, `:candidate_activity_json_schema`; `CandidateRefreshPropertyRouter` keeps the `candidate_refresh.v1` clause (campaign_repair.v2 builds its nested schema through it). FieldTypeHints untouched.
Deleted schema-side: router clauses for my contract names (JsonSchemaPropertyRouter, ExecutionArtifactPropertyRouter, StrategyPlanningPropertyRouter, TimelineReportPropertyRouter, CandidateRefreshPropertyRouter/Dispatch diff clauses), `Schema.json_schema("candidate_activity.v1")` special case and `JsonDocument.candidate_activity`, `PlanDeltaJsonSchema`, `RealizedStateSnapshotJsonSchema`, two execution-state providers, `StateRefreshArtifactValidation`.
## Schemas / oracle
Schema diffs: candidate_refresh, freshness_report, invalidated_candidate, campaign_repair.v2 (`$defs`), bundle (DEC-C5e-1, `oracle_expected.md`). Only type corrections, no runtime change.
## Bugs / notes
- Schema type bugs fixed (DEC-C5e-1). `resource_filter_report.v1` own schema still types `invalid_resource_summary_inputs` as object (not mine).
- `refactor/scripts/C4/contract_closure.py` fails on this branch before my change (it parses `layers.exs` for a `{:campaign, [paths: ...` form R1 rewrote); not run.
- candidate_rejection model_limits literal remains in the spec (producer does not expose them in `capabilities/0`).
- Specs duplicate inline fragments (`ActivityContext`, `SourceWindow`, policy decision...) per root; dedupe when campaign_repair converts.
- `candidate_refresh_spec/source_reports.schema.json` is 1.2 MB of data (D2a to replace).
