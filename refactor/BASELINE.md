# Baseline (M0)

Commit d8049280 (decomp/integration). Command in each package: `mix test` (default tags, nothing
excluded), run concurrently on one machine (macOS, 4 suites in parallel plus oracle builds), so
wall times are inflated and include compilation. Logs: S1 scratchpad, not kept.

| Package | Tests | Passed | Failed | Wall (incl. compile) | ExUnit time |
|---|---|---|---|---|---|
| packages/orbital_core | 541 | 541 | 0 | 149 s | 131.1 s |
| packages/orbital_planning | 29 | 29 | 0 | 72 s | 35.9 s |
| packages/orbital_dynamics | 6112 | 6109 | 3 | 796 s | 709.5 s |
| apps/orbital_workbench | 48 | 48 | 0 | 203 s | 167.1 s |

## Known failures (BUG-PRE-2), all in `OrbitalDynamics.GoldenArtifactTest`

1. `test checked-in campaign plan matches the deterministic study run path` (test/orbital_dynamics/golden_artifact_test.exs:277)
2. `test checked-in repair artifact matches the public V2 repair facade` (golden_artifact_test.exs:~469)
3. `test checked-in strategy artifact matches the public V3 strategy facade` (golden_artifact_test.exs:~677)

Each fails an `assert ... ==` between the checked-in artifact and a freshly generated one.
Anything else failing after a node is a regression.

## Oracle

Baseline corpus: `$ORBITAL_ORACLE_HOME/baseline` (395 files, 139 MB). Full generate about 40 s warm.
Determinism: baseline vs a second generate (`tools/oracle check`) is identical (395 files) once the
volatile paths in `tools/orbital_oracle/lib/orbital_oracle/volatile.ex` are ignored. 32 jobs, 1
recorded error (`study_mission_plan_checkout`, BUG-S1-1). See tools/orbital_oracle/README.md.
