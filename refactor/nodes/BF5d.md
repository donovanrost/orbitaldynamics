# BF5d Spec follow-ups from C6u2
Status: PARTIAL (items 1 and 4 done, item 3 partly, item 2 only as a declared table)

## What changed
- **Item 4 (done).** 57 stale "Transitional bridge" comments replaced by one line; `layers.exs` "bridged specs still call" comments reworded (`scripts/BF5d/strip_bridge_comments.py`).
- **Item 1 (done).** `OperatorReviewRowContracts`, `SchedulerHandoffRowContracts`, `SchedulerHandoffSourceReviewRowContracts` moved from orbital_review to orbital_replanning (`Orbital.Replanning.Contracts.*`, their only caller). The four `*RowCallbacks` modules and the keyword tables in `OperatorReview.PackageSpec.Checks` and `HandoffManifest.ManifestSpec.Checks` are deleted; ~300 callback names became direct calls (`scripts/BF5d/inline_row_callbacks.py`). DEC-BF5d-1. `PackageSpec.Checks.validate_row_links/3` and `ManifestSpec.Checks.validate_source_review_row/3` (pure pass-throughs) removed. Row contracts kept in the replanning `contracts` layer; layering passes unchanged.
- **Item 3 (partly).** Primitive checks pruned from `CampaignPlan{Optimizer,Assumption,Horizon,Provenance}Contracts` (`scripts/BF5d/prune_chunks.py`). Restored for `CampaignPlanScoreContracts` and `CampaignPlanTargetCommitmentContracts` (schema tests failed: the spec does not derive ranked-timeline / target-commitment row shapes). `CampaignRepairReplacementRankingContracts` was tried and reverted (a stale-envelope schema test failed; the spec does not derive the nested `activities[*].repair` rows). The repair handoff modules contain no primitive pipelines. `StrategyRecommendationEligibility` / `CampaignStrategyProducedSurface` pruning needs the >30 min `campaign_strategy.v4` snapshot and was not attempted.
- **Item 2 (partial, no engine change).** `CampaignRepairSpec.Checks.validate/2`: 173 regular steps (whole-artifact validators, and `source_*` field validators taking `(path, value)` or `(value)`) are now a declared `@declared_checks` table run by one reducer (`scripts/BF5d/declare_repair_source_checks.py`); 22 irregular steps stay in the pipeline. 763 -> ~660 lines. The fields are still not `contract/1` fields of the spec.
- Merged `decomp/integration` (BF5c) cleanly.

## Gate
`tools/gate orbital_artifact`: GATE PASS, 113 steps (after merging decomp/integration with BF5c, stale builds deleted).

## Targeted tests
- orbital_dynamics `campaign_equivalence_test` (non-slow, 34) and the `artifact_spec` + `schema/campaign_plan_*` set (464): pass.
- orbital_dynamics `schema`, `operator_review`, `handoff_manifest`, `candidate_refresh`, `operational_readiness`, `timeline_feedback` (non-slow): 1504 passed (run before the merge).
- After the BF5c merge: `artifact_spec` + operator_review + handoff_manifest + `schema/campaign_plan_*` + `schema/*handoff*` (non-slow): 1001 passed.
- Slow `campaign_repair.v3` equivalence (run through a temporary tag, not committed): passed in 5 min after the repair table change.

## Oracle
`tools/oracle check`: identical to integration (399 files), 32 jobs, 0 errored.

## Out-of-scope edits
None.

## Bugs logged
None.

## Decisions logged
DEC-BF5d-1.

## Follow-ups
- Item 2 proper: add an engine facility to declare per-field semantic checks in the spec (e.g. `field :source_x, ..., check: {Mod, :fun}`), then generate the `source_*` steps from the spec fields and delete the table. Needs the exported schema to stay unchanged.
- Item 3 rest: declare the nested row shapes in the plan (ranked timelines, target commitments) and repair (`activities[*].repair`) specs, then prune score / target-commitment / replacement-ranking contracts; strategy modules need the slow v4 snapshot.
- The package-level callback list `package_callbacks/0` in `OperatorReview.PackageSpec.Checks` and function-argument injection in `SchedulerHandoffManifestContracts` / `OperatorReviewPackageContracts` remain (not in scope).
