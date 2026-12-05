# D2c Lineage stage migration: provenance
Status: DONE (one follow-up: the timeline preservation review packages are still built by an orchestration module, DEC-D2c-2)
## What changed
- Every family's provenance stage is declared in `campaign_evidence/families/<family>/provenance.ex` and registered in `Families.Provenance` (41 families: the two D1 pilots, 37 migrated, and the timeline preservation stage that reads review packages as data and is not in the registry). The registry is the only entry point: `replay/2`, `source_report_fields/2,3`, `summary/4`, `source_reports/1`, `branch_summary/2`.
- Deleted: `candidate_refresh/replay_summary/` (105 modules, 10,066 lines) and its facade `ReplaySummary` (197 lines), the 19-module `SourceReportSummary.Assembly` tree (450 lines, now one 20-line module that merges the registry fields), and `SourceReportProjection` (232 lines, the engine's `Project` replaced it). `CandidateRefresh.*_replay_summary/1` call `Provenance.replay(family, refresh)`.
- Concept rename: "replay summary" code concept is now the *provenance projection* (`Families.Provenance`, `provenance.ex`, `Provenance.replay/2`). The artifact fields (`..._replay_summary` models, `not_granted_by_..._replay_summary` assumptions, `source_report_*` field names) are unchanged.
- Back-edge fixed: `Families.TimelinePreservation.Provenance` reads `%{"package" => review package, "branch_package" => review package | nil}` as data and does not reference `OperatorReview`. The `OperatorReview.from_*` calls moved to `CandidateRefresh.TimelinePreservationInput`, the orchestration module used by `CandidateRefresh.timeline_preservation_replay_summary/1` and `SourceReportSummary.Assembly`. Removing that last call needs preservation rows built below the collect and provenance stages (see Follow-ups).
- A family replay no longer calls `SourceReportSummary.build/1` (the whole summary) to read one entry; it reads `Families.Provenance.source_reports/1`.
- Engine additions (`orbital_lineage`, domain-free, unit-tested, 44 tests): `identity: true` projections, `{suffix, replay_field}` flag names, `contract_mode: :any`; `Project.copy` `{output, how, field}`, `:strict_map`, `:nonempty_map`; ops `:all_families_count`, `:counts_by_family`, `:merge_numeric_list_maps`; flags `:positive_at :any_present :any_nonempty_list :member :map_except :map_key_prefix`; `Aggregate.integer/2`.
## Size (orbital_dynamics lib, whole node vs the D2b merge `e50ce2e87`: +4,511 / -9,736 over 166 files)
- Before: `replay_summary/` + facade 10,263 lines, assembly + `SourceReportProjection` 709 lines (10,972 together).
- After: 5,840 lines of provenance declarations and hooks for the 37 migrated families plus the registry (about 180), the preservation input (100) and the assembly (20). Without the engine's shared code: `-47%`.
- Where the lines went: boilerplate families (candidate diff/rejection, command window, constraint, maneuver review, contact/resource filter, timeline diff/integrity/feedback/dependency impact/lifecycle..., operational timeline, resource projection, the validation trio, provider counteroffer, quality gate, readiness) are 40-160 lines each, flags and field lists as data, against 100-400 lines before. The hooks that stay (genuine logic): station calendar (355), station reservation (372), contact contention resolution (401), storage/downlink pressure (395), objective gap (290, three families at once), timeline preservation (281), validation safety case (204), contact intent (190), contact contention (168), the single-state builder (183).
## Gate
`tools/gate orbital_artifact`: PASS (69 steps) at the final commit.
## Targeted tests
- `test/orbital_dynamics/candidate_refresh` (884): 883 pass; the one failure is BUG-D2b-1 (`freshness_unknown_build_test.exs:9`).
- The 67 other test files that mention replay summaries, source report summaries, source report pressure fields or timeline preservation (campaign planner, schema, validation): 1,148 tests, all pass (the one failure of that run, `strategy_provider_counteroffer_source_report_test`, asserted the old provider counteroffer branch `source` and passes after BUG-D2c-1 kept it).
- `cd packages/orbital_lineage && mix test`: 44 pass.
## Oracle
`tools/oracle check` against the current integration corpus reports 47 differing files, all `schemas/*` (46) and `study_results/manifest_field_reference.json`: that corpus was refreshed after this branch started (C5g specs and D2b2 merged), and none of the paths are provenance fields. Against a corpus generated from the node's base commit `e50ce2e87` (scratch copy, `tools/oracle generate` there, `tools/oracle diff base mine`): identical except `git_revision` and the bytes it adds (3 files). `study_mission_plan_checkout` errors as before. Nothing to declare in `oracle_expected.md`.
## Out-of-scope edits
- `Families.ContactAllocation.Provenance` and `Families.LinkCapacity.Provenance` (D1 pilots): `assumptions:` replaces their `model:` string (the registry derives it). Provenance files only otherwise.
- `SourceReportSummary` (the summary-stage entry module) is untouched except that `build/1` is the old `Assembly.build/2` caller; `Common` keeps its readers for D2b2.
## Bugs logged
BUG-D2c-1 (provider counteroffer candidate-source `source`, behaviour kept). The freshness test failure is BUG-D2b-1.
## Decisions logged
DEC-D2c-1 .. DEC-D2c-4.
## Follow-ups / notes for downstream nodes
- Preservation rows: the collect stage declares preservation reports for the planner only; a `refresh:` part plus moving `OperatorReview.TimelinePreservation`'s row builder below the stages would let `TimelinePreservationInput` go (D2f/D3).
- `SourceReportSummary.{ContactIntent,ContactContention,ContactContentionResolution}` correlation helpers are still summary-stage modules used by the provenance hooks (D2b2 territory).
- `SourceReportSummary.Common` has helpers now used only by the contact allocation pilot; D2b2 can inline them.
- The registry rebuilds each family declaration on every call (`declaration/0` is data built in a function); fine for refresh-sized work, memoize if a hot path appears.
