# D2f Lineage stages: review rows and handoff rows
Status: PARTIAL (handoff rows, package counts, synthetic issue rows and the three largest review-row literals done; the other operator review row literals and walkers remain)
Scripts: `refactor/scripts/D2f/` (`gen_handoff.py` generates the manifest row specs from the old modules; `gen_review.py` turns a review row literal into a spec; `dedupe_helpers.py`, `dedupe_pilots.py`, `fix_imports.py`, `prune_unused.py`, `pack_lists.py`, `package_counts.py`).

## What changed
- `OperatorReview.PackageBuilder`: the 47 `Enum.count(rows, &(&1["review_type"] == ...))` fields are a `@type_counts` table over one `Enum.frequencies_by`.
- `OperatorReview.RowSupport` (new): the helpers 40 operator review modules copied privately (`encode_value`, `stringify_keys`, `review_id`, `compact_map`, `non_empty_map`, `first_map`, `build_package`, the matched policy escalation, `policy_bound`). Encoding goes through `Orbital.Artifact.Encoding`; provider results through `ProviderResultNormalization`. Only text-identical copies were deleted; modules with a different `provider_result_values` variant keep their own `provider_result_artifact_value`.
- Handoff rows: all 35 `CadenceImport.*ManifestRow` modules, `ReviewRowBuilder` and `ReviewRowDispatch` are deleted (callback threading gone). `families/<family>/handoff_rows.ex` declares each (`spec/0`, `spec/1` for the contact/resource suppression pair, `bind:` for per-row values) and `Families.HandoffRows` is the registry: `row/2` dispatches by review type, `build/4` takes extra env (strategy branch recommendation), `header/4` is the shared leading block. Strategy branch and proposed contact rows are specs too.
- Review rows: `families/{operational_timeline,timeline_feedback,command_window}/review_rows.ex` are specs generated from the three largest row literals (the OR modules keep walkers, preambles and call `Rows.build`). `Families.ReviewRows` registers the families that declare review rows (`package/3`, used by `OperatorReview`).
- D1 follow-up: link capacity's synthetic issue rows (unmatched, ambiguous, invalid policy) are one `@issues` table plus `issue_spec/1`.
- Engine (`Orbital.Lineage.Rows`, unit tested): `merge:` (`{:take, keys}`, `{:merge_fun, f}`, `{:merge_env_fun, f}`, `{:merge_call, name, args}`, `{:update, f}`) and `via: [{reader, keys}]`.
- Collect: the `review_rows/5` rebuilders were already `review:` declarations (D2a); no OperatorReview/CadenceImport call remains in `campaign_evidence` collect or `candidate_refresh/source_reports` (checked by grep).

## Line counts (vs the integration tip 058aeaa68, lib only)
| area | deleted | added |
|---|---|---|
| operator_review (+ operator_review.ex) | 3,373 | 487 (RowSupport 130) |
| cadence_import (+ cadence_import.ex) | 5,261 | 9 |
| campaign_evidence/families (handoff, review specs, registries, pilots) | 667 | 3,449 |
| orbital_lineage engine | 1 | 54 |
Net about -4.8K lib lines. Passthrough key lists are `~w` sigils.

## Gate
`tools/gate orbital_artifact orbital_lineage`: see the final report of the node run.
## Targeted tests
`test/orbital_dynamics/{operator_review,cadence_import,campaign_evidence}` and every test mentioning CadenceImport / link capacity / contact allocation / operator review / operational timeline / command window: only the known failures (BUG-INT-1/4, timeline_test:825, capabilities_test:293, Level5Workflow contract count). `cd packages/orbital_lineage && mix test`: 51 pass.
## Oracle
`tools/oracle check`: identical to integration (397 files).
## Out-of-scope edits
None beyond call sites in `operator_review.ex` and `cadence_import.ex`.
## Bugs logged
None new.
## Decisions logged
DEC-D2f-1.
## Follow-ups / notes for downstream nodes
- Remaining operator review row literals (about 1.9K lines: station_calendar, suppression, contact_intent, contact_contention, resource_projection, timeline_diff, quality_gate, optimization_review, ...) still hand-built; `gen_review.py --apply <file> <Family> <dir> [--via fn]` converts a literal whose preamble is plain assignments (set `MIN` for the entry threshold; multi-literal modules need a literal index option).
- The candidate_refresh walkers (`candidate_refresh_rows`, `result_artifact_rows`, ~60 lines per OR module) are identical in shape and should become one declared walk.
- `CadenceImport.OperationalFeedbackManifestContext` and `StrategyRecommendationContext` still thread `callbacks`.
- `Families.HandoffRows.header/4` could take `has_import` from the spec data; D3c can merge `GenericReviewPassthroughFields` into the generic spec.
