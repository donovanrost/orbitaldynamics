# D2b Lineage stage migration: summary
Status: PARTIAL (20 of 36 summary families declared; the rest keep their legacy summarizer behind the same registry)
## What changed
- `Families.Summary` is now the whole summary stage's entry point: one table `family => {summary key, :plain | :deduplicated, declaration module | legacy summarizer}`, `input_provenance/1` (replaces `&InputProvenance.build/1` in 35 call sites, `refactor/scripts/D2b/input_provenance_callers.py`) and `report_input_summary/2`. The deduplication of result-artifact reports shadowed by direct mission state reports (DEC-D2b-1) is private to it.
- Deleted the `SourceReportSummary.InputProvenance` tree (60 files: definitions, report sources, collection functions, deduplication, compaction) and the `Common` micro-modules (`AggregateMaps` tree, `FieldValues`, `ReportCounts`, `ValueCounts`, `TrustBoundaries`, `AggregateDelegates`): `Common` is one file whose merges delegate to `Orbital.Lineage.Aggregate`.
- Declared (`families/<family>/summary.ex`, readers `git mv`ed to `families/<family>/summary/report.ex`, `refactor/scripts/D2b/move_hooks.py`): schema_validation, validation_safety_case, freshness, refresh_budget, constraint, candidate_diff, candidate_rejection, quality_gate, operational_readiness, timeline_publication, timeline_dependency_impact, timeline_activity_precondition, timeline_lifecycle_state, timeline_transition_application, timeline_diff, timeline_integrity, contact_filter, objective_satisfaction, objective_tradeoff, score_term. Old mains deleted (`candidate_diff_rejection`, `freshness_budget`, `objective_gap` held two or three families each). `SourceReportSummary.TimelineDiffIntegrity` keeps only `timeline_diff_report_source/1` (an operational feedback source descriptor, D2e territory).
- Shared hook module `Families.SourceRows` (`trust_boundaries/3`, `identity_fields/3`) for the row-based families.
- Engine (`orbital_lineage`, domain-free, +138/-14 lib, +95 test, 39 tests, DEC-D2b-2): reader shorthands, `{:or_empty, kind}`, `Aggregate.table/2`, `trust: :report | {:report, entries}` and `{:fun, f}` entries, `counts: false`, and the `{:routes, ...}` step (direction routing).
## Size (stage `candidate_refresh/source_report_summary/`)
- Before: 172 files, 14,696 lines. After: 66 files, 8,336 lines (-6,360), plus the new declarations in `families/*/summary.ex`: 20 files, 1,716 lines, the registry (217) and `SourceRows` (51); the readers moved with `git mv` (about 3.3K lines) are neutral.
- Old main modules of the 20 families: about 2,590 lines; their declarations: 1,716 (-34%). The shrink is smaller than hoped because the declarations keep the old field tables (that is the data) and the readers are genuine report logic. Registry + `Common` rewrite replaced about 1,500 lines of plumbing (InputProvenance 1,100, Common aggregate micro-modules 400).
- orbital_dynamics lib vs the D2a merge: +2,170 / -4,405 (renames detected); orbital_lineage lib +138 / -14.
## Remaining (16 families, still `&Legacy.X.report_input_summary/1` entries in the registry) and why
- Genuine two-source or sub-summary logic that needs engine support first: `contact_intent` (raw intents vs compact summaries merged, direction routing with capacity pack demand, 540 lines), `provider_counteroffer` (row fields, then import-readiness / plan-impact / review sub-summaries that replace row fields and drop empties), `model_acceptance` and `timeline_activity_state` (row-or-compact fallbacks per field), `station_calendar`, `station_reservation` and `contact_contention{,_resolution}` (correlation modules; one correlation engine step would serve all, candidates for D2c's projection work too), `resource_filter` / `resource_projection` (also `report_from_summary` conversions used by collect), `operational_timeline`, `timeline_feedback`, `command_window` / `maneuver_review` (each also carries an operational feedback `*_report_source/1`, D2e's callers).
- Routes: `resource_filter`, `command_window`, `maneuver_review` use the same `{:routes, ...}` step; `link_capacity` / `contact_allocation` (pilots) could adopt it (-40 lines).
- `Families.ContactAllocation.Summary.*` readers (D1 move) were not split: they are correlation hooks (guide: they stay hooks).
- `Assembly` (350 lines) and the `SourceReportSummary.build/base_fields` part belong to D2c (provenance).
## Gate
`tools/gate orbital_artifact`: PASS (69 steps, after each commit's content).
## Targeted tests
- 669 test files that mention source reports, candidate refresh or the campaign planner (after the registry/Common step): 4,602 tests; 7 failures, all present on the integration tip 504512e9a (verified on a scratch copy): BUG-D2b-1 (6) and the known `GoldenArtifactTest` (BUG-PRE-2).
- After the family batches: `test/orbital_dynamics/candidate_refresh` (884), 203 files for timeline/contact filter families (2,608), 206 files for the objective/constraint families; the same pre-existing failures only (8 timeouts under machine load passed on rerun with `--timeout`). Lineage: `cd packages/orbital_lineage && mix test` 39 pass.
## Oracle
`tools/oracle check` reports 23 differing schema files against the *current* integration corpus: that corpus was refreshed by later merges (C5f specs) after this branch started; all of them are schema paths unrelated to D2b. Compared against a corpus generated from the integration commit this node started from (504512e9a, scratch copy): identical except `git_revision` and the bytes it adds (3 files). `study_mission_plan_checkout` errors as before.
## Out-of-scope edits
- 35 call sites in `replay_summary/**`, `candidate_refresh/build.ex`, `families/provenance.ex`: `&InputProvenance.build/1` -> `&Families.Summary.input_provenance/1`, alias removed. `build_warnings.ex`: the moved `ContactFilter` reader.
## Bugs logged
BUG-D2b-1 (six tests failing on the integration tip).
## Decisions logged
DEC-D2b-1, DEC-D2b-2.
## Follow-ups / notes for downstream nodes
- D2c: `Common` (EncodedValue, NormalizedToken, StableIds, Direction, NumericValue) is still used by `replay_summary/**`; its merge functions are one-line delegates to `Aggregate` and can be replaced by `Aggregate` calls when those files are migrated. Delete `Assembly` with the provenance stage.
- A next D2b pass: finish the 16 families above, then delete `Common`'s remaining readers and `Counts`.
