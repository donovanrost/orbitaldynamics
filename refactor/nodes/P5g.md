# P5g Finish the strategy Checks
Status: DONE

## What changed
- **Spec engine (item 1).** Chose typed declarations over enforcing schema keywords on `:json_term` (DEC-P5g-1): new type `:null` and `map_of(..., key_pattern:)`; new fragments `CampaignStrategySpec.{ContentIdentity, EvidenceBinding, RegistryEntry, Counterfactual}`; registry entries, counterfactual, identity and evidence bindings in `CampaignStrategySpec.HardFeasibility` and `StrategyRecommendationSpec` are typed. Exported schemas byte-identical (schema export task: no diff). Unit tests: `packages/orbital_artifact/test/orbital/artifact/spec/null_and_key_pattern_test.exs`.
- **Prune (item 2).** `StrategyRecommendationEligibilityContracts` 1302 -> 678 lines: all shape steps (registry, counterfactual, identities, bindings, thresholds, blockers, stable ids, consts) and ~300 lines of dead hand-built schema functions removed; replay rules kept (DEC-P5g-2). `CampaignStrategySpec.Checks` is a thin pipeline.
- **Split (item 3).** `CampaignStrategyProducedSurfaceContracts` 3874 -> 36-line entry plus `.../campaign_strategy_produced_surface_contracts/`: RecommendationEvidence 547, EventSummary 476, EventFacets 606, TimelineFacets 374, BranchEvidence 288, ResourceProjection 583, FeedbackEvidence 329, RepairEvidence 337, ReportSurfaces 353, Support 87 (DEC-P5g-3). Pipeline order unchanged; `layers.exs` unchanged (same path prefix); namespace-cycle check on.
- **Slow timeout (item 4).** `campaign_equivalence_test` `@moduletag timeout: 7_200_000` (DEC-P5g-4); still excluded by default.
- Scripts: `refactor/scripts/P5g/{delfuns,analyze_split,split_produced_surface,prune_header}.py`.

## Gate
`tools/gate orbital_artifact`: GATE PASS, 117 steps.

## Targeted tests
orbital_artifact 94 passed; orbital_replanning 3872 passed; orbital_dynamics non-slow campaign_equivalence 34 and strategy_recommendation_eligibility 15 passed. Slow snapshot (once, after all changes, `--include slow --only slow:true`, 1961 s): 12 passed, including `campaign_strategy.v4` and `campaign_repair.v3`, without a local timeout override.

## Oracle
`tools/oracle check`: identical to integration (399 files), 32 jobs, 0 errored.

## Out-of-scope edits
`StrategyRecommendationSpec` counterfactual reuses `CampaignStrategySpec` fragments.

## Bugs logged
None.

## Decisions logged
DEC-P5g-1 .. DEC-P5g-4.

## Follow-ups
- Malformed counterfactual/identity/binding values now yield one "must match one of the declared alternatives" issue at the field.
- The strategy snapshot's 800-mutation cap never reaches the eligibility fields, so mutation coverage there comes from unit tests only.
