# P5j pressure-event tables
Status: DONE. After merging integration (P5h): `tools/gate orbital_artifact` PASS (117 steps); orbital_replanning_evidence 156 passed; orbital_replanning 3997 passed; `tools/oracle check` identical to integration (399 files, 32 jobs, 0 errors); also identical after each batch.
## What changed
- 1. Merged the repeated helpers into `PressureSupport`: `put_feedback_weight_fields/2` (4 copies), `put_observation_quality_feedback_fields/2` (2 copies). The two private `timeline_diff_pressure_branch/3` wrappers (and the 4-arity one) are gone: `TimelineDiffPressureEvents.pressure_branch/4` takes `policy \\ %{}`.
- 2. New `Orbital.ReplanningEvidence.PressureEvent` engine (spec map: type, scope, reason, reviewable, fields, extra, key, identity, prefixes, rows). Converted whole, ten families: quality gate, model acceptance, schema validation, operational readiness, validation safety case (batch A); candidate diff, candidate rejection, provider counteroffer, refresh freshness, refresh budget (batch B). Public API of each module unchanged.
- `PressureSupport.put_row_fallbacks/3`: the `put_operator_review_row_fallback` chains (candidate diff, freshness, budget, realized feedback) are now field lists.
- Batch C tables: `ConstraintDownlinkShortfallPressureEvents` (context-path x field tables replace about 60 `get_in` lines), `ConstraintResourceMarginPressureEvents` (15 metric clauses generated from one comprehension), `RealizedFeedbackPressureEvents.review_row` (32-call chain to a list).
- Not converted (DEC-P5j-1): realized feedback, operational timeline, timeline diff events and the `*_feedback_events` / `*_pressure_branches` builders: multiple event kinds per row with per-kind logic, no common spec.
## Lines (lib, `cat | wc -l`)
- orbital_replanning_evidence: 41,225 -> 40,710 (-515, includes the new 100-line PressureEvent and about 40 lines added to PressureSupport)
- the 13 `*_pressure_events` modules: 2,494 -> about 1,930
## Proof
- `snapshot_events.exs`: seeded fuzz of all pressure-event modules (pressure_event, pressure_branch, review_row, pressure_row, source, events), rows stored with the snapshot and replayed; 0 mismatches after each batch.
- `compare_old_new.exs` (old module from git vs new on dense rows) for provider counteroffer, candidate rejection, refresh budget, realized feedback, constraint modules: 0 mismatches; `compare_downlink.exs`: 0 mismatches, 2,048 of 6,000 rows pressing.
## Scripts
`refactor/scripts/P5j/`: merge_helpers.py, snapshot_events.exs, compare_old_new.exs, compare_downlink.exs.
## Decisions logged
DEC-P5j-1.
## Follow-ups
- Operational timeline / realized feedback / timeline diff event builders could share a "feedback event tail" helper (derivation_reasons, feedback_source, feedback_scope, feedback_key, trust_boundary), about 45 literal sites; not done because each also computes per-kind fields and the tails differ in key fallbacks.
