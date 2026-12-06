# BF4 Bug-fix batch 4: contact-intent assumption, certificate error paths, validation speed
Status: DONE

## What changed
- BUG-INT-6: `Orbital.Contacts.ContactPlanning.LinkCapacity.report/…` now reports the numeric effective `assumptions.downlink_rate_mb_s` (`Encoding.numeric_value/1 || 1.0`). The failing path was the embedded `link_capacity_report`, not the plan: the test's policy holds `"2.0"`, the planner parses it (`estimated_throughput_mb == 140.0`), the report copied the raw string. Producer was wrong; spec stays non-nullable (DEC-BF4-1).
- BUG-C7-1: engine fix in `Orbital.Artifact.Spec.Validator`: a struct is reported once as `must be a map` at its own path (`$.claim`) instead of `__struct__` plus every field as undeclared keys. The other expectations were pre-C5a (cascade, issue-envelope) and are updated with justification (DEC-BF4-2): `$.id` identity errors are asserted on the replay checker (`ContractChecks`), shape errors accepted at or below the expected path, the envelope marker is required exactly once only when a list hits the bound (new `marker_required?` argument, default true). No test deleted, skipped or weakened to a non-assertion.
- Performance (DEC-BF4-3): `Facets.flat_names/0`, `synonyms/0` and `Activity` preserved fields became compile-time constants; `Spec.Validator` caches vocabulary/const/regex resolution per validation, skips path-string building for valid scalars. New test: struct carrier in `semantic_mode_test.exs`.
- `refactor/scripts/BF4/validate_bench.exs`: benchmark (cold/warm wall time and reductions).

## Performance
`cd packages/orbital_dynamics && mix run ../../refactor/scripts/BF4/validate_bench.exs`, `Schema.validate_artifact` on `study_results/leo_constellation_campaign_strategy_v3.json` (35 MB), machine load average about 12 (other nodes running), so wall times are noisy; reductions are the stable metric.

| | before | after |
|---|---|---|
| warm reductions | 241.8 M | 125.5 M |
| warm wall (median of 3) | 3.2 s | 1.8 s |
| cold first call | 5.4 s | 3.4 s |
| `:tprof` call-time total / calls | 16.4 s / 166 M | 7.7 s / 82 M |
| campaign / repair_v2 artifacts (warm reductions) | 2.4 M / 2.2 M | 1.1 M / 1.0 M |

Findings: the hot spots were `Facets.flat_names/0` (about 20 M calls per strategy validation, from `Timeline.Model.capabilities/0` called per row via `Activity.capabilities/0`, 14 k calls), per-field path-string construction in the spec validator (5 M fields), and per-value vocabulary/regex resolution. Remaining cost is the per-field walk of 5 M fields in `Validator.field_issues` and `AuthorityContext.ContextSpec.Checks.contains_authority_evidence?` (4 M calls, governance, left alone). The 2.7x suite slowdown noted at M2/M3 is therefore partly real (about 2x work per strategy validation, now removed) and partly machine load. The strategy test group (7 files incl. three capabilities tests: 96 tests) passed in 418 s wall at load average 12 (470 s CPU); no clean before number exists on this machine, so that figure is not a comparison. `timeline_test.exs`: 109 passed in 3.1 s.

## Gate
`tools/gate orbital_artifact`: GATE PASS, 97 steps.

## Targeted tests
- orbital_dynamics: `campaign_contact_intents_test.exs` (2), `optimizer_local_search_certificate_test.exs` (47), `validation/local_search_optimization_certificate_fixture_test.exs`, `optimizer_local_search_output_budget_test.exs`, `timeline_test.exs` (109), the strategy files above: all pass. artifact_spec/link_capacity run result in the final message.
- orbital_artifact 86, orbital_optimization 20, orbital_contacts 14: pass.

## Oracle
`tools/oracle check`: identical to integration (397 files); `study_mission_plan_checkout` errors as on integration. No oracle_expected entry needed.

## Out-of-scope edits
- `packages/orbital_contacts` (producer fix), `packages/orbital_activity` (facet table constants): required by the fixes/profile.

## Bugs logged
- None new. BUG-INT-6 and BUG-C7-1 set to fixed; BUG-M2-2 gets a BF-4 note.

## Decisions logged
DEC-BF4-1, DEC-BF4-2, DEC-BF4-3.

## Follow-ups / notes for downstream nodes
- `contains_authority_evidence?/1` (governance) walks the artifact 4 M calls per strategy validation; a memo or single-pass would cut another few percent.
- `Validator.field_issues` remains the dominant cost (5 M field visits); a compiled per-spec validator is the next step if more speed is wanted.
- Certificate validation: the replay checks are skipped when shape errors exist (DEC-C5a-4); `ContractChecks` stays hostile-input hardened and is asserted directly.
