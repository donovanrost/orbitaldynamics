# P5d campaign_evidence split analysis
Status: DONE
## What changed
Read-only analysis; no code changed. Added `refactor/analysis/P5d_split_report.md`, `P5d_module_map.exs` (598 modules), `P5d_check.txt`, `P5d_stats.txt`, `P5d_inventory.txt`, `P5d_external_callers.txt`, `P5d_external_edges.tsv`, `P5d_file_assignment.json`, `P5d_lift_replanning.txt`, `P5d_dup_estimate.txt`, and `refactor/scripts/P5d/` (build_map.py, check_map.py, lift_analysis.py, dup_estimate.py, README.txt).
Recommendation: no sub-packages; move the code to its only consumer. 249 files / 41.5K lines are replanning-only (-> `orbital_replanning`, `Orbital.Replanning.Evidence.*`), 24 / 3.0K campaign-only (-> `orbital_campaign`), 1 / 1.0K review-only (-> `orbital_review`); evidence keeps 313 files / 48.1K (shared by campaign and replanning, plus the review kernel). No `packages.exs` change.
## Gate
Not applicable (no code changes).
## Targeted tests
None.
## Oracle
Not run.
## Out-of-scope edits
None.
## Bugs logged
None.
## Decisions logged
None (proposal pending orchestrator decision; suggested wording is in the report's last section).
## Follow-ups / notes for downstream nodes
- P5e: step plan in report section 7. Two campaign tests (`planner/repair_candidate_refresh_model_limits_source_test.exs`, `planner/strategy_source_report_registry_test.exs`) move to replanning with the 68 evidence tests.
- Re-run `build_map.py` and `check_map.py` at P5e start; P5a/P5b touch nearby files.
- After P5e: shrink by declarations (~8-12K lines estimated), and consider a separate `orbital_replanning_evidence` package only if replanning's size hurts.
