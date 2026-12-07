# P5i evidence grid shrink and dep trim
Status: PARTIAL (items a, b and the deps done; item c converted only the duplicated parts)
## What changed
- a. `RiskContext`: 34 per-family modules (1,681 lines) replaced by `Families.RiskContext.Declarations` (+ `.Timeline`) and `RiskContext.Vocabulary` (names used by two or more families, 108 fields); the registry expands bare names. Replanning `Risk`: 22 of 27 data-only modules fold into `Risk.Declarations` (+ `.Timeline`); the 5 with helper functions (contact_allocation, freshness, refresh_budget, timeline_publication, validation_safety_case) keep their module. Declarations proven equal to a pre-change snapshot (`check_risk_context.exs`, `check_risk_table.exs`).
- b. `Collect`: 20 of 46 modules that held only `declaration/0` fold into `Collect.Declarations` (496 lines, clauses by family); the other 26 have helpers or attributes and stay. Declarations equal to the snapshot (`check_collect.exs`, 0 mismatches). Fewer lines than P5d guessed (about 1K): collect data is keyword bodies with computed keys, so only module boilerplate goes.
- c. Not done as a declaration engine. The pressure/feedback builders are 8.7K lines of mostly bespoke logic; only exact duplicates were factored into `Orbital.ReplanningEvidence.PressureSupport` (single-event branch wrapper, sources-to-branches loop, `put_if_present`, `put_operator_review_row_fallback`, `operator_review_trust_boundary`, `feedback_event_trust_boundary`, `low_feedback_factor?`): 22 modules converted whole by `dedupe_pressure_helpers.py`. Plan for more: (1) `put_observation_quality_feedback_fields` and `put_feedback_weight_fields` (2 copies each, ~30 lines), the two `timeline_diff_*_pressure_branch` copies; (2) the event-field maps of the 13 `*_pressure_events` as `{event_key, row_key, transform}` tables over one `pressure_event/…` engine, family by family with the repair/strategy tests in orbital_replanning as proof; expected ~1-2K, not 8-10K, because the rest is per-family decision logic.
- Deps: `orbital_governance` and `orbital_resources` removed from `orbital_replanning_evidence` (`packages.exs`, `mix.exs`, README, root graph); each has one or two uses with no lower wrapper, but both are in the transitive closure (campaign_evidence/contacts) and `--strict` accepts that. `orbital_lineage` kept: 48 files use it (family engine), not single-use. `orbital_contacts` kept (campaign_evidence needs it anyway, one direct use).
## Lines (lib, non-blank-agnostic `cat | wc -l`)
- orbital_campaign_evidence: 48,057 -> 47,323 (-734)
- orbital_replanning_evidence: 41,520 -> 41,225 (-295, including the new 90-line PressureSupport)
- total -1,029 (P5d estimate 8-12K was optimistic; the grid is data plus per-family logic, not boilerplate)
## Gate and tests
`tools/gate orbital_artifact` PASS (117 steps). Full suites: campaign_evidence 13, replanning_evidence 156, campaign 904, review 101 passed; replanning 3872 passed. `tools/oracle check` identical to integration (399 files, 32 jobs, 0 errors) after the table batches and again at the end. `mix orbital.packages --strict` OK.
## Scripts
`refactor/scripts/P5i/`: gen_risk_context.exs, check_risk_context.exs, gen_risk_table.py, check_risk_table.exs, gen_collect_table.py (its multi-line alias regex needed a manual fix of one alias), check_collect.exs, dedupe_pressure_helpers.py.
## Decisions logged
DEC-P5i-1, -2, -3.
