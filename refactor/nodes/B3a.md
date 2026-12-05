# B3a Move mission analysis out of orbital_core
Status: DONE
## What changed
- New package `packages/orbital_mission_analysis` (deps: orbital_core, transitional until E3). `git mv` of the whole MissionAnalysis tree and `mission_analysis.ex`, the 20 `orbital_dynamics.mission.*` tasks, their tests (392 tests total), `independent_plan_fixture`, `studies/` -> `priv/studies/`, `docs/mission_planning`, `priv/validation/*`, `dev/*.exs`. Module names unchanged; `refactor/renames/orbital_mission_analysis.exs` maps `OrbitalDynamics.MissionAnalysis` -> `Orbital.MissionAnalysis` (B3b refines).
- B2's nine mission layers moved into the new package's `layers.exs` (plus a `tasks` layer for `mix`); orbital_core's `layers.exs` keeps foundation/dynamics/analysis/tasks. orbital_core contains no MissionAnalysis.
- Relative `"studies/..."` reads in lib and tasks became `Application.app_dir(:orbital_mission_analysis, "priv/studies/...")` (script `refactor/scripts/B3a/rewrite_study_paths.py`); validation bundle `app_dir` calls point at the new app; `BaselineCheck` manifest digest updated.
- packages.exs: transitional edges (see DEC-B3a-3). orbital_dynamics, orbital_planning (test only) and the workbench depend on the new package. Oracle jobs/README point at the new package.
- Root and package READMEs updated.
## Gate
`tools/gate orbital_core orbital_mission_analysis`: PASS (21 steps; includes planning, propagators_nx, dynamics, `orbital.packages`).
## Targeted tests
orbital_mission_analysis full `mix test`: 392 pass. orbital_planning `test/orbital_dynamics/mission_analysis`: 14 pass. orbital_dynamics distributed_study_runner_test: 3 pass. orbital_core `mix test`: 169 pass. Workbench `mix compile`: OK (workbench tests not run).
## Oracle
`tools/oracle check`: all mission/* jobs ok; remaining diffs are the pre-existing noise (candidate_refresh/leo_campaign byte counts, ground_track null) plus the already-failing `study_mission_plan_checkout`; identical to B2.
## Out-of-scope edits
orbital_planning/orbital_dynamics `mix.exs` and tests (study path, fixture path); workbench `mix.exs` and `workbench_test.exs` (studies path); tools/orbital_oracle jobs.ex and README.
## Bugs logged
None.
## Decisions logged
DEC-B3a-1..3; oracle_expected entry for the baseline bundle hash.
## Follow-ups / notes for downstream nodes
- `docs/mission_planning/*_observation.json` still record historic `studies/...` strings (data, not rewritten).
- `docs/mission_planning/orbital_events.md` and `event_verification.md` describe core event code; move them in an events node.
- orbital_planning's `command_delivery_test` stays (needs Communications) and depends on MA test-only; B3b/F nodes should move it or remove the edge.
- B3b must repartition `priv/studies`, `priv/validation`, `dev/` and `docs/` across the new packages and refine the rename map.
