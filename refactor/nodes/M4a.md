# M4a Full suites, oracle, triage (test half of M4)
Status: DONE
## What changed
- No code changes. Ran `mix test` in all 27 packages and `apps/orbital_workbench`, `tools/oracle check --against baseline`, and diffs of the new corpus against the R3 and M3 corpora. Wrote `refactor/milestones/M4.md` and `refactor/milestones/M4_raw/`.
- `refactor/BUGS.md`: added BUG-M4-1..4; status lines updated for BUG-C1-1, BUG-S1-2, BUG-G4b1-1 (fixed), M4a confirmation lines on BUG-INT-6 and BUG-C7-1.
## Gate
Not applicable (no code changes).
## Targeted tests
Full suites: 7182 tests in the packages, 4 failures (dynamics 2, campaign 1, studies 1), workbench 48 green. See M4.md.
## Oracle
Against baseline: 521 files differ, the same set as M3; against R3 integration: identical (397); against M3: only the declared G4a `lint_task` string. `study_mission_plan_checkout` errors as at baseline (BUG-S1-1).
## Out-of-scope edits
None.
## Bugs logged
BUG-M4-1 (campaign test paths), BUG-M4-2 (studies test vs Scenario text), BUG-M4-3 (Level5 builder literal), BUG-M4-4 (30-minute equivalence test).
## Decisions logged
None.
## Follow-ups / notes for downstream nodes
- Final BF: M4-1, M4-3, M4-2 with R3-2, M4-4 (default exclusion of the slow test). Triage of the rest is in M4.md.
- M3 reported a 7182 package total; its rows sum to 7187. Now 7182; no static test was removed (the -5 is in generated tests, unattributed).
- The oracle wrote `current-decomp-M4a` into the orchestrator's oracle home (the tool's design).
