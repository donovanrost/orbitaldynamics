# BF2 Bug-fix batch for spec-migration regressions
Status: DONE (golden test BUG-E5-1 / PRE-2 / A1-1 and the layer-cycle and Orekit-script bugs are out of scope and unchanged)

## What changed
- **BUG-INT-4 (nullability), audit.** `refactor/scripts/BF2/null_audit_generate.exs` (new tree: for 127 spec contracts, every declared field of up to three `study_results/` base artifacts is set to null and to a wrong-kind control value; spec outcome recorded), `null_audit_old.exs` (same corpus through the OLD validators, built from `git archive 5670afaa9^`, the commit before C2), `null_audit_compare.py` (lists the fields the spec rejects as null although the old validator accepted it), `add_nullable.py` + `nullable_fields.tsv` (the applied list). 20680 mutations. 251 fields: spec rejected null, old accepted. 221 of them the old validator never looked at (the wrong-kind control passed too): left strict. 30 were type-checked yet accepted null: `nullable: true` on 25 declarations (29 paths: freshness_report and candidate_refresh `freshness_report` x4 numbers, cadence_import_manifest `source_artifact_type`, contact_allocation_report 3 sub-reports, contact_contention_resolution_summary fraction map, quality_gate_report / operational_quality_gate_summary `source_operational_readiness_gate` x4, station_calendar_report `assumptions`, strategy_recommendation `risks_remaining`, timeline_activity_precondition_summary `preconditions` and `assumptions`). `campaign_plan.generated_at` was reverted: `campaign_plan_identity_contracts_test` pins it as a plain date-time string.
- **Root cause**: `refactor/scripts/C2/schema_to_spec.py` derived nullability only from the old exported schema (`"type": [x, "null"]`); old validators accepted null through `expect_optional_*` helpers with plain-typed schemas. The converter now takes `--nullable <audit tsv>`.
- Not reproducible: `campaign_plan` `assumptions.downlink_rate_mb_s` (optional number; accepts null at all five places). `contact_intents[].approval_status` was an enum miss: candidate_refresh admits `not_evaluated` (DEC-BF2-2); the campaign_plan fragment keeps the enum (its recorded old validator enforced it).
- **BUG-INT-5**: `link_capacity/summary.ex` emits `contact_ids` / `selected_contact_ids` as `[]` (the old registry and validator required them too). Test `test/orbital_dynamics/link_capacity_summary_empty_ids_test.exs`.
- **BUG-INT-2**: `operational_timeline_report` `model_limits` message is "must match timeline model limits" (the old wording).
- **BUG-C5g-1 family**: `validation_reference_fixtures.json` and `schema_validation_batch_report_v1.json` regenerated (211 fixtures / 156 files, contract count 129; script `regen_reference_fixtures.exs`); pins 210 -> 211, batch fixture counts 155 -> 156, Level5 `artifact_contract_count` 128 -> 129; the `study_checkpoint` fixture gets observations in the test support; `manifest_field_reference` fixture expects the current `(?![\s\S])` stable-id pattern; `validation_test` asserts the nested and the rollup status message separately (the spec runs semantic checks only after nested checks pass).
- **BUG-C5c-1**: `contact_intent` `timeline_integrity_issues[]` declares `type` (required), not `issue_type`.
- **BUG-D2d-1**: `{:numeric_not_in, [nil, 0, 0.0]}` in the readiness/validation risk kinds.
- Schemas regenerated (`mix orbital_dynamics.schema.export --all`, `manifest.schema.export`).

## Gate
`tools/gate orbital_artifact` (every dependent package): compile, format, tests-compile and layers PASS for orbital_artifact, assurance, astro, bench, events, foundation, lineage, mission_*, optimization, orbit_data, planning, studies; at orbital_dynamics `format` failed on the first pass (new test file / edited specs), fixed with `mix format`; `tools/gate orbital_dynamics` then PASS (5 steps incl. `orbital.packages`).

## Targeted tests
- `packages/orbital_planning`: `mix test` 78 passed.
- `packages/orbital_dynamics`: `mix test test/orbital_dynamics/schema test/orbital_dynamics/artifact_spec test/orbital_dynamics/validation_test.exs test/orbital_dynamics/link_capacity_summary_empty_ids_test.exs test/orbital_dynamics/candidate_refresh/freshness_unknown_build_test.exs test/mix/tasks/{orbital_dynamics.level5_workflow_test,orbital_dynamics.schema.lint_test}.exs test/orbital_dynamics/study/manifest_test.exs --exclude slow`: 1522 passed. `timeline_test.exs` + `capabilities_test.exs`: 115 passed.

## Oracle
`tools/oracle check`: 32 files differ, all `schemas/*.json` (type gains `"null"` on the nullable fields, `contact_intent` `issue_type` -> `type`, `candidate_refresh` `approval_status` enum, bundle); declared in `oracle_expected.md` (BF-2). No `study_results` or other artifact differs: the link capacity summary and the risk kinds do not change any corpus output (no empty-selection summary, no integer-zero risk count in the corpus).

## Out-of-scope edits
- `packages/orbital_lineage/lib/orbital/lineage/match.ex`: doc sentence for `numeric_not_in`.
- Producer change in `orbital_planning` (`link_capacity/summary.ex`), as the task allows.

## Bugs logged
No new entries. Updated: BUG-INT-2, INT-4, INT-5, D2b-1, C5g-1, C1-1, C5c-1, D2d-1, R1-3, M1-1.

## Decisions logged
DEC-BF2-1 .. DEC-BF2-4.

## Follow-ups / notes for downstream nodes
- The audit reaches only fields that appear in a `study_results/` base artifact; contracts without a checked-in base (and list elements beyond the first) are unaudited. 221 old-unchecked null cases stay strict.
- The spec engine runs a contract's `semantic_checks/2` only when its nested contracts validate, so a mutation that breaks a nested report no longer also reports the outer rollup message (old validators reported both).
- `schemas/` and the two checked-in study artifacts are generated: re-run the export / lint / `regen_reference_fixtures.exs` after any spec change.
