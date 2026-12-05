# E4a orbit_data package
Status: DONE
## What changed
- New package `orbital_orbit_data` (deps astro; mix.exs also lists artifact and foundation directly). It holds `OrbitData` (orbit_data.ex) and `orbit_data/**` (AcceptedPlanningState, AcceptedStateContract(+Checks), Covariance, OemInterpolation, OmmMetadata, TleMetadata), moved with `git mv` into `lib/orbital_dynamics/`, same relative paths.
- The generated placeholder `lib/orbital/orbit_data.ex` was deleted (it would collide with the rename of `OrbitalDynamics.OrbitData` to `Orbital.OrbitData`). Its layers.exs path is `orbital_dynamics/orbit_data`.
- Residual core layers.exs no longer lists orbit_data. planning and dynamics mix.exs gained `orbital_orbit_data`. The planning entry in packages.exs gained it too.
- `refactor/renames/orbital_orbit_data.exs` written (8 modules). Script: `refactor/scripts/E4a/move.sh`.
- No orbit-data data files exist (no OEM/OPM fixtures on disk; tests use inline strings).
## Gate
`tools/gate orbital_orbit_data orbital_core`: PASS, 21 steps.
## Targeted tests
Residual core had no orbit-data tests. The top-package tests `orbit_data_test`, `orbit_data_oem_interpolation_test` and `input_integrity_test` all use `Schema` or the facade, so they stay. Run in orbital_dynamics: 69 pass.
## Oracle
`tools/oracle check`: identical to integration (395 files). The `study_mission_plan_checkout` error is the known pre-existing one.
## Out-of-scope edits
None.
## Bugs logged
None.
## Decisions logged
None.
## Follow-ups / notes for downstream nodes
- C2's pilot spec beside `AcceptedStateContract` must be reconciled into packages/orbital_orbit_data/lib/orbital_dynamics/orbit_data/ on merge.
- The orbit-data tests in the top package can move down once Schema decouples (F-nodes).
- Core's mix.exs deps are unchanged (ModelValidation and others still use them).
