# D2d Lineage stage migration: risk
Status: DONE (size reduction is about half of the old code, below the 60-80% estimate; see Size)
## What changed
- **Risk rows** (`Families.Risk`): 27 families declare `families/<family>/risk.ex` (the two D1 pilots plus 25 migrated: candidate diff and rejection, command window, contact filter, freshness, model acceptance, objective gap, operational readiness and timeline, maneuver review, provider counteroffer, quality gate, refresh budget, schema validation, station calendar, the timeline family, timeline feedback, validation safety case). The 25 `*_replay_risk` functions in 9 modules and 6 submodules are gone; the concept is now the risk of a provenance summary, the artifact values (`candidate_source.<family>_replay_summary` feedback sources) are unchanged. `Families.Risk.indicators/2` replaces `CandidateSourceReplayRisk` and no longer replays all 27 summaries before dropping the suppressed ones. Declarations carry `suppressed_by` (a `RiskKinds` spec).
- **Risk kinds** (`Families.RiskKinds`): `strategy_pressure_risk/` (11 modules, 46 `*_count` and 26 predicates) is one lookup table of `Match` specs with `match?/2` and `count/2`. `strategic_score_terms`, `BranchComparisonContext.RiskFields` and the station reservation test call it.
- **Risk context** (`Families.RiskContext`): `RecommendationRiskContext` (28 modules and a facade) is one `risk_context.ex` per family (32 declarations) and a registry (`context/2`, `context_keys/1`, `field_pairs/1`, `all/2`, `contexts/0`). `CadenceImport.StrategyRecommendationContext`, `OperatorReview.StrategyRecommendation` and `StrategyRecommendationManifestRow` call `RiskContext.all/2` and `all_context_keys/0` instead of 30 merges each; `contracts/strategy_handoff_contracts.ex` reads field pairs and contexts from the registry (out-of-scope edit, see below).
- **Event indicators**: the seven fall-through modules are `CampaignPlanner.EventRiskIndicator.declarations/0` (39 event types as row declarations over the event) and `EventRiskIndicator.Hooks` (dynamic resource field names, degraded spacecraft activity-type rows, relay severity and reason, the downlink gap reason). `PressureRiskFields` is one `fields(kind)` table.
- Engine (`orbital_lineage`, domain-free, 50 tests): `Match` (new predicate language), `Context` (Match specs, `{:first, spec, keys}`, `field_pairs/1`), `Risk` (`copy:`, `keys:`, `merge:`, ordered `bind:`, `{:values, _}`, `{:union, _}`, `{:first, _}`, `{:priority, _, _}`, `{:if_any_in, ...}`, `{:tokens, _}`, `{:cond, ...}`, `{:keys_except, ...}`, `{:nested_values, ...}`, `{:fun, _}`, `keys/2`, `sorted/1`).
- Scripts (`refactor/scripts/D2d/`): the generators that produced the declarations from the old modules (read from the node's base commit through `oldsrc.py`), the call-site rewrites, and `risk_overrides.py` (the computed fields).
## Size (`orbital_dynamics` lib, old area -> declarations that replace it)
| old area | before | after |
|---|---|---|
| CP `*_replay_risk` (9 modules + 6 submodules) | 2,753 | 1,740 (27 `risk.ex` incl. the 2 pilots' 166, registry 91) |
| `event_risk_indicator/` (8 files) | 1,866 | 1,245 (table 1,032, hooks 213) |
| `strategy_pressure_risk/` (12 files) | 1,060 | 359 (`RiskKinds`) |
| `pressure_risk_fields/` (7 files) | 1,094 | 380 |
| `RecommendationRiskContext` (30 files) | 4,027 | 1,764 (32 `risk_context.ex`, registry 117) |
| total | 10,800 | 5,488 (about -49%, -52% without the pilots' pre-existing files) |
- Whole node vs the integration tip: +7,235 / -11,213 over 173 files (includes engine, tests, scripts and docs). The lines that are left are mostly the data itself (about 960 context field pairs, the copied field lists of the 25 migrated rows, the 39 event rows); the logic (the 50 `*_count` functions, the 28 near-identical `context/1` bodies, the fall-through chain) is gone.
## Gate
`tools/gate orbital_artifact`: PASS (69 steps) at the final code state; documentation edits followed.
## Targeted tests
- `cd packages/orbital_lineage && mix test`: 50 pass.
- `mix test test/orbital_dynamics/{campaign_planner,campaign_evidence,schema,operator_review,cadence_import}`: 3434 of 3438 pass; the four failures are known and not caused by this node: `CampaignContactIntentsTest` and `CampaignRepairStrategyContractsTest` / `CampaignRepairSourceContactIntentHandoffContractsTest` setup (BUG-INT-1, BUG-INT-4: specs reject null / enum), `ValidationEvidenceContractsTest` x2 (BUG-C1-1 family: the reference fixture count is 210 against 211).
- New: `test/orbital_dynamics/campaign_evidence/risk_stage_test.exs` (14) for the registries, the kinds, the rows and the event indicators.
- Differential checks (scratch scripts, run against the old modules before deleting them): 30 contexts old vs new on synthetic risks (identical except DEC-D2d-2), 25 families x 20 variants of provenance summaries (identical), 39 event types x 10 variants x with and without nulls (identical, 390 non-empty), 46 counts and 26 predicates over 79,740 sampled risks (identical).
## Oracle
`tools/oracle check`: identical to the integration corpus (397 files); `study_mission_plan_checkout` errors as before. Nothing to declare (`oracle_expected.md` says so).
## Out-of-scope edits
- `contracts/strategy_handoff_contracts.ex` (C5f's area): six `RecommendationRiskContext.X.field_pairs()` calls, the `__info__` reflection over `*_context_keys` and `apply(RecommendationRiskContext, ...)` now call `Families.RiskContext`; the context atoms in `@strategy_recommendation_risk_context_specs` lost the `_context` suffix.
- `strategic_score_terms.ex`, `branch_comparison_context/risk_fields.ex`, `strategy_risk_indicators.ex`, `strategy_recommendation_builder.ex` (unchanged call, `PressureRiskFields.fields/1` kept), and the two tests that called the deleted modules (`strategy_recommendation_pressure_handoff_test.exs`, `strategy_station_reservation_allocation_challenge_test.exs`; same assertions).
## Bugs logged
BUG-D2d-1 (integer zero counts count as pressure in the readiness and validation kinds; behaviour kept).
## Decisions logged
DEC-D2d-1 .. DEC-D2d-4.
## Follow-ups / notes for downstream nodes
- D3a: `RiskKinds` and `EventRiskIndicator` are where the pressure branches and events of D3a read their kinds; the event table is the natural source for `Rows` event specs.
- `CadenceImport.StrategyRecommendationContext` and `OperatorReview.StrategyRecommendation` (D2f) still hold the same ~250-line hand-written context for the generic recommendation fields, candidate rejection and provider counteroffer; they are `Context` declarations in waiting (`candidate_rejection`, `provider_counteroffer` would be two more families).
- The tails of the risk context declarations (feedback sources, scopes, keys, trust boundaries, derivation reasons) repeat in every family; a shared `fields` suffix would save about 150 lines.
- BUG-D2d-1 is worth fixing with its own oracle declaration: the `0` versus `0.0` comparison moves risks between the readiness, import, training, schema and resource kinds.
- `Families.Risk` keeps the old row order (a keyword list); sort it when the order no longer matters to a stable sort tie.
