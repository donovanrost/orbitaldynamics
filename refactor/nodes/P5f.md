# P5f Strategy Checks pruning and the last callback injection
Status: PARTIAL (item 2 done; item 1 pruned where the spec already enforces, json_term shape declarations not done)

## What changed
- **Item 2 (done).** No `callbacks: [` / `Keyword.fetch!(callbacks` left in `packages/*/lib`.
  - orbital_activity: `PreconditionContext` and the four facet context builders take only `activity`; wrappers delegate straight to the policy modules. `ReferenceIdPolicy` gained `normalize_stable/2`, `stable_id_value_of/1`; the unit-interval alias table moved into `FieldValuePolicy` (single copy, `Normalize.unit_interval_field_aliases/0` delegates). The four facet contexts moved to `Orbital.Activity.Timeline.Normalize.*` (they called the timeline policies, Normalize called them: a Facet<->Timeline namespace cycle, check stays ON); `refactor/renames/orbital_activity.exs` targets updated. Unused private delegators in `Normalize` removed.
  - orbital_contacts: `ContactAllocationReportContracts` calls its own row/group/count validators and the lower-layer contracts directly; the four report callbacks that pointed up to spec Checks became catalogue `validate_embedded` calls (same contract ids and paths). `ContactAllocation.Checks`: callbacks arities, `default_callbacks`, `row_callback`/`group_callback` deleted.
  - orbital_timeline: `TransitionApplicationChecks`, `OperationalTimelineValidation`: callbacks arities and defaults deleted.
  - Scripts: `refactor/scripts/P5f/inline_facet_callbacks.py`, `move_facet_contexts.py`.
- **Item 1 (partial).** `prune_chunks.py` (C6u2 method) removed primitive steps the spec derives from `StrategyRecommendationEligibilityContracts` (top-level eligibility, evaluation and hard_feasibility steps: 30 steps) and `CampaignStrategyProducedSurfaceContracts` (`operational_feedback_provenance` 10 steps), plus dead helpers/imports. Replay rules (`ensure`, identity, binding, count checks) kept.
  - Not done: declaring `source_evidence_registry.entries`, `counterfactual`, `hard_feasibility` evidence-binding/parameter-identity json_term shapes with enforced constraints (patterns/`oneOf` are still not enforced on json_term), so the registry, counterfactual, evidence-binding, threshold and blocker primitive steps remain. `CampaignStrategySpec.Checks` and `StrategyRecommendationSpec.Checks` had no primitive steps to prune.
- Lines in packages/*/lib vs integration before P5e merge: +373 / -743 (includes the moved facet files counted as changes).

## Gate
`tools/gate orbital_artifact`: GATE PASS, 117 steps (after merging P5e; stale builds deleted; a 113-step pass before the merge).

## Tests
- orbital_activity 9, orbital_contacts 72, orbital_timeline 84, orbital_artifact 90, orbital_replanning 3869: all pass (run before the P5e merge; the merge was rename-only for my files).
- orbital_dynamics `campaign_equivalence_test`: non-slow 34 pass; slow run (module timeout raised locally to 2 h, not committed; `--include slow --only slow:true`, 1912 s): 12 passed, including `campaign_strategy.v4` and `campaign_repair.v3`.
- The slow snapshot was not re-run after the P5e merge (merge touched none of the strategy Checks/spec/contract files).

## Oracle
`tools/oracle check`: identical to integration (399 files), 32 jobs, 0 errored.

## Out-of-scope edits
`refactor/renames/orbital_activity.exs` (four target names).

## Bugs logged
None.

## Decisions logged
None.

## Follow-ups
- Engine support for pattern / `oneOf` constraints on `:json_term` (or typed declarations of the registry, counterfactual and evidence-binding shapes), then prune the remaining primitive steps in the eligibility contract (~25) and produced-surface contract.
- `StrategyRecommendationEligibilityContracts` (still ~1250 lines) and `CampaignStrategyProducedSurfaceContracts` (~3870) remain over the 800-line guideline.
