# D2a Lineage stage migration: collect
Status: DONE
## What changed
- Every family's collection runs on `Orbital.Lineage.Collect` declarations: 44 files `campaign_evidence/families/<family>/collect.ex` (the two D1 pilots plus 42 new; one family per report kind, 12 of them planner-only or refresh-only) registered in `Families.Collect`. Candidate refresh side: 38 report kinds; planner side: `*_source_reports` modules call the registry (`Collect.mission_state_reports/2`, `prior_plan_reports/2`, `summaries/3`, `candidate_refresh_source_inputs/1`).
- Deleted: `CandidateRefresh.SourceReports.*` (35 files incl. `Collection`), `CampaignPlanner.SourceReports.Collection`, `Families.Collect.reports_fun/1`. The call sites (`source_objectives`, `build_ground_network`, `operational_feedback/source_reports`, `unavailable_resource_candidate_filter`, `source_report_summary/input_provenance/**/collection_functions`, `replay_summary/.../selection`, `result_artifact_sources`, `realized_activity_source_rows`) call `Collect.refresh_reports(:family, refresh)`; `operational_feedback/source_reports.ex` and `build_ground_network` source lookups became a family table.
- Moved (hook code, `git mv`, ported off `Collection` by `refactor/scripts/D2a/port_hook_module.py`): `Families.QualityGate.Summaries` (518), `Families.ProviderCounteroffer.Summaries` (406), `Families.StationReservation.HoldSummary` (187).
- Engine (`orbital_lineage`, domain-free, +256/-71 lib, +181 test, 35 tests): key groups, predicate language, `:as_summary` rules, `:also` sources, per-source `:inherit`, review `row:`/`defaults {:fun}`/`report.rows|counts|extra`, `matching_rows/3`, `embedded_reports/2`, `with_provenance/2`, public `planner_artifacts/3`, planner options `self suffix transform keep inherit list_paths` (see LINEAGE_GUIDE).
## Size
- Candidate refresh collect stage: 4311 lines of `source_reports/*.ex` (485 of them `Collection`) -> about 2,900 lines of declarations + hooks in 44 `collect.ex` files (no family is larger than the code it replaced: e.g. constraint 63 -> 41, command_window 77 -> 45, resource 407 -> 198+84, schema_validation 239 -> 191, timeline_diff 275 -> 169).
- Planner collect stage: `CampaignPlanner.SourceReports.Collection` (256) and the collection bodies of 19 `*SourceReports` modules (about 590 lines) -> `CampaignPlanner.SourceEntries` (79) and one-line registry calls (about 80 lines in the modules).
- orbital_dynamics lib, whole node vs the D1 merge: +3,498 / -6,088 (net -2,590), of which 1,111 lines are the moved hook files counted on both sides. orbital_lineage lib +256/-71.
## Hooks that remain, and why
- Genuine report logic that stays code: review-row splitting/counting (`contact_contention`, `contact_filter`, `station_calendar`, `resource_projection`, `resource_filter`, `maneuver_review`, `operational_timeline`, `provider_counteroffer` cost fields), summary-to-report conversions (`resource_projection` flow summary, `station_reservation`, the three moved modules, `contact_contention_resolution`/`resource_filter` via `SourceReportSummary.*`), rebuilding a report from review rows (`schema_validation`, `operational_readiness`), the timeline family summaries built from review rows (`timeline_{diff,transition_application,activity_precondition,dependency_impact,publication}`, ~800 lines; D3b consolidates the CP counterparts).
- `CampaignPlanner.SourceEntries`: `{report, path}` swap for the planner consumers (DEC-D2a-3); removal belongs to D3c1.
## Gate
`tools/gate orbital_artifact`: PASS (69 steps).
## Targeted tests
669 test files that mention source reports, candidate refresh or the campaign planner: 4,560 tests, all pass except `GoldenArtifactTest` "checked-in campaign plan matches the deterministic study run path" (BUG-PRE-2, fails on integration too). Before the node: same set, same single known failure. Lineage: `cd packages/orbital_lineage && mix test` 35 pass (27 before).
## Oracle
`tools/oracle check`: identical to the integration corpus (395 files); `study_mission_plan_checkout` errors as before.
## Out-of-scope edits
- Feedback files (D2e territory) changed only the alias and the calls of the deleted `Collection` (`Collection.` -> `SourceEntries.`): `prior_activity_context`, `strategy_prior_plan_candidates`, `operational_feedback_sources`, `activity_source_rows*`, `direct_operational_feedback`, `maneuver_review_result_artifact_rows`, `branch_refresh_source_inputs`, `station_reservation_pressure_reports`; CR `operational_feedback/{result_artifact_sources,realized_activity_source_rows}` use `Orbital.Lineage.Collect.artifacts/2`.
## Bugs logged
none.
## Decisions logged
DEC-D2a-1 .. DEC-D2a-4.
## Follow-ups
- D3c1: flip planner consumers to `{path, report}` and delete `SourceEntries`; unify the planner's top-level `trust_boundary` helper (`SourceEntries.inherit/2`, feedback files only) with the provenance policy.
- D2b: the three moved summary-to-report modules and `SourceReportSummary.{ContactContentionResolution,ResourceFilter}.report_from_summary` are summary code; fold them into the summary declarations.
- Collection behaviour changes absorbed by the oracle but worth knowing: keyword lists in collected reports are maps (DEC-D1-2); the planner puts an inherited trust boundary into `provenance` (as for the pilots).
