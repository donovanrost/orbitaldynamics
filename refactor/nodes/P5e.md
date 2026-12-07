# P5e campaign_evidence split
Status: DONE
## What changed
- Replayed P5d's `build_map.py` / `check_map.py` on the P5e start state: same split (249 / 24 / 1 / 313 files), all checks zero. The module map differs from P5d's only by the P5c `Common.*` moves. Assignment copy: `refactor/scripts/P5e/file_assignment.json`.
- New package `orbital_replanning_evidence` (`Orbital.ReplanningEvidence`, deps: campaign_evidence, contacts, governance, lineage, resources; registered in `packages.exs`; `orbital_replanning` depends on it). No catalogue or app-env registrations.
- `refactor/scripts/P5e/move.py` (git mv + `rename_map.exs`), `apply_rename.sh` (mix orbital.rename, applied directly: 274 modules, 325 references, 863 aliases, 0 files moved by the tool), `move_tests.sh`. Pairs recorded in `refactor/renames/orbital_campaign_evidence_split_p5e.exs` (applied).
- Moved: 249 files to orbital_replanning_evidence (relative paths kept under `orbital/replanning_evidence/`), 24 to orbital_campaign (`Orbital.Campaign.Evidence.*`, 4 contract helpers `Orbital.Campaign.Contracts.*`), 1 to orbital_review (`Orbital.Review.Families.ContactAllocation.SummaryReviewRows`).
- Tests: 69 replanning-only evidence tests to orbital_replanning_evidence (module names `Orbital.ReplanningEvidence.*Test`); 3 stay in evidence. The two campaign tests P5d names moved to `orbital_replanning/test/orbital/replanning/planner/` (they need campaign and replanning_evidence, which only orbital_replanning sees; module names `Orbital.Replanning.Planner.*`). `study_results` symlink added to the new package (one test reads it).
- `layers.exs`: new package has producers + contracts; evidence loses its (now empty) contracts layer; campaign/review need none (evidence files sit in the default producers layer, contracts in the contracts layer). Namespace-cycle check still on everywhere.
- READMEs: new package, evidence, campaign, replanning, root README table and dependency graph.
- Sizes after (lib files / lines): evidence 313 / 48.1K; replanning_evidence 250 / 41.5K; replanning 250 / 50.5K; campaign 279 / 48.9K; review 221 / 43.8K.
## Gate
`mix orbital.packages --strict` OK (31 projects). `tools/gate orbital_artifact`: PASS (117 steps). First run failed on one alias the rename left unused (`SourceDetails`, the alias target stayed while its children moved); removed it.
## Targeted tests
Full suites: replanning_evidence 156, campaign_evidence 13, review 101, campaign 904, replanning 3872 passed (all green; evidence's former 169 = 156 + 13).
## Oracle
`tools/oracle check`: identical to integration (399 files, 32 jobs, 0 errors). `apps/orbital_workbench` compiles.
## Out-of-scope edits
Root README (table and graph).
## Bugs logged
None.
## Decisions logged
None (DEC-ORCH-4 followed). Test destination for the two campaign tests: replanning, not the new package (they call `Orbital.Campaign.CandidateRefresh`).
## Follow-ups / notes for downstream nodes
- The rename tool leaves an `alias A.B` of a staying parent whose children moved, writing the children fully qualified; check for unused aliases after a split.
- Declared-dependency list of the new package is wider than strictly needed (contacts, governance, resources are one reference each); trim if desired.
- Declaration-shrinking of the evidence grid (P5d section 4) is still open.
