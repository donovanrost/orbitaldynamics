# P5b Spec-engine per-field checks and Checks/injection cleanup
Status: PARTIAL (steps 1, 2, 3 and 5 done; step 4, the strategy Checks, not attempted)

## What changed
- **Step 1, engine.** `Orbital.Artifact.Spec` fields take `check: {module, function}` or `{module, function, extra_args}`. After the primitive checks (and under the same `:after_primitives` / `:after_own_primitives` rule) the validator calls `module.function(issues, "$.field", value, ...extra_args)` for each top-level field that has one (value `nil` when absent), after `semantic_checks/2`. No effect on exported JSON Schemas. Documented in the `Spec` @moduledoc; unit test `packages/orbital_artifact/test/orbital/artifact/spec/field_check_test.exs`. DEC-P5b-1.
- **Engine fix.** `:json_term` fields with `const:` were never enforced (the quick path accepted any value). Now enforced; schema unchanged. DEC-P5b-2.
- **Step 2.** The 76 `{:field, ...}` rows of the repair `@declared_checks` table (the `source_*` fields plus `timeline_transition_application_report`, `source_candidate_refresh_*`, `source_validation_records`) are `check:` options on the spec fields of `CampaignRepairSpec`. The 5 `{:value, ...}` rows are plain pipeline steps; the 92 `{:artifact, Module}` whole-artifact steps stay as an `@artifact_checks` module list run by a one-line reducer (they are not field checks). The three-shape table, its comment and the three `run_declared_check` clauses are gone. `CampaignRepairSpec.Checks`: 662 -> 458 lines; the spec grows by the declarations (formatter spreads long `check:` tuples). Script: `refactor/scripts/P5b/declare_field_checks.py` (first half; the rest is described at its end).
- **Step 3.** Primitive checks pruned from `CampaignPlanScoreContracts` (-18 lines), `CampaignPlanTargetCommitmentContracts` (-33) and `CampaignRepairReplacementRankingContracts` (-54), verified by the schema tests. To let the spec derive what the old code checked: `ranked_timelines[*].score_terms` is `:map` (same schema), and the replacement-ranking `model` / `selection_scope` / `global_optimization` use `const:` (same schema, enforced thanks to the engine fix). Kept, because the spec cannot express it: score-term key requirements and numeric values, `ActivityContracts` rows (the contact-family `allOf` rule is schema-only), `priority` number-or-string, duplicate selected IDs, rank / priority value rules and the sorted/unique/known-value pressure lists. DEC-P5b-4.
- **Step 4 (not done).** The strategy Checks (`StrategyRecommendationEligibilityContracts` 1382 lines with ~38 primitive steps, `CampaignStrategyProducedSurfaceContracts` 3905 lines with ~13, `CampaignStrategySpec.Checks`, `StrategyRecommendationSpec.Checks`) were inspected, not pruned. The eligibility contract interleaves `ensure`-based replay rules with closed-map and type steps, and the spec declares several of those objects as `json_term` with schema-only constraints (`source_evidence_registry.entries`, `counterfactual`), so a prune is only safe after first declaring those shapes with enforced constraints; every attempt costs a 30+ minute `campaign_strategy.v4` snapshot run. Plan below.
- **Step 5.** `OperatorReviewPackageContracts` and `SchedulerHandoffManifestContracts` moved from orbital_review to `Orbital.Replanning.OperatorReview.PackageSpec.Contracts` and `Orbital.Replanning.HandoffManifest.ManifestSpec.Contracts` (their only callers; the row validators they were injected with live in replanning). `package_callbacks/0`, the three function arguments and the `is_function` guards are gone; helpers are called directly and `validate/3` is `(issues, path, artifact)`. The two `PackageSpec.Checks` / `ManifestSpec.Checks` entry points shrank accordingly. DEC-P5b-3. `refactor/renames/orbital_review.exs` targets updated.
- Lines in `packages/*/lib`: +591 / -639 against integration (the spec gained the declarations; `CampaignRepairSpec.Checks`, the three pruned contracts and the injection code lost ~560).

## Gate
`tools/gate orbital_artifact`: GATE PASS, 113 steps (stale builds deleted first; includes `mix orbital.layers` for every dependent).

## Targeted tests
- orbital_artifact 90 (incl. 3+1 new field-check tests), orbital_campaign 762, orbital_review 101, orbital_replanning 2200: all pass.
- orbital_dynamics `schema`, `operator_review`, `handoff_manifest*`, `artifact_spec` (non-slow equivalence), `candidate_refresh`, `timeline_feedback`, `operational_readiness`, `schema_export*`, `mix` tasks: 1843 passed, 2 excluded.
- Slow equivalence snapshots (`--only slow:true`, module timeout raised to 2 h locally, not committed): `campaign_repair.v3` and `campaign_strategy.v4` both pass (2 passed, 2113 s) on the final state. `campaign_repair.v3` also passed (450 s) after step 2 alone.

## Oracle
`tools/oracle check`: identical to integration (399 files), 32 jobs, 0 errored. Exported schemas unchanged (schema equivalence tests: "derived schema equals the checked-in schema file").

## Out-of-scope edits
`refactor/renames/orbital_review.exs` (two target names), `Spec.Validator` json_term quick path (DEC-P5b-2).

## Bugs logged
None.

## Decisions logged
DEC-P5b-1 .. DEC-P5b-4.

## Follow-ups / notes for downstream nodes
- **Step 4 plan (strategy Checks).** (1) Declare enforced shapes in `CampaignStrategySpec` for `recommendation_eligibility.source_evidence_registry.entries`, `counterfactual`, `evaluations[*].hard_feasibility` (today `json_term` + schema-only constraints; `const:` on `json_term` now works, patterns/`oneOf` do not), keeping the exported schema through `schema:` overrides. (2) Prune the `require_fields` / `expect_type` / `expect_one_of` / `expect_non_negative_integer` steps of `StrategyRecommendationEligibilityContracts` (~38) and `CampaignStrategyProducedSurfaceContracts` provenance steps (~13) one function at a time. (3) One slow `campaign_strategy.v4` run (about 35 min) per batch; restore any step the snapshot shows as `missing_in_new`.
- The ~92 whole-artifact `{:artifact, Module}` steps of `CampaignRepairSpec.Checks` are a plain module list; they could become per-family field checks if the handoff modules were rewritten to take `(issues, path, value)`.
- Other `callbacks:` keyword lists remain outside this node's scope (e.g. `orbital_activity` facet `build(activity, callbacks)` modules).
- `quick_valid?` for `:json_term` now defers to constraints: any future `json_term` with `min`/`max`/`pattern`/`const` is enforced.
