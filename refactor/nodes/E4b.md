# E4b optimization package
Status: DONE
## What changed
- New package `orbital_optimization` (deps artifact, astro, foundation). Moved from residual core: `Search.{Grid,Local,MonteCarlo}`, `Optimizer.{Comparison,LocalSearch,LocalSearch.Feasibility,LocalSearchCertificate(+Contract,ContractChecks)}` and 3 search tests (13 tests).
- `LocalSearchCertificate.ValidationEnvelope` moved to orbital_artifact as `Artifact.ValidationEnvelope` (DEC-E4b-1).
- planning and dynamics gained the optimization dep; core's `analysis` layer removed; `packages.exs` updated.
- `refactor/renames/orbital_optimization.exs` written (-> Orbital.Optimization.*); artifact map gained ValidationEnvelope.
## Gate
`tools/gate orbital_optimization orbital_core`: PASS, 21 steps. Artifact checked by hand (compile --warnings-as-errors, format, layers): OK.
## Targeted tests
orbital_optimization: 13 pass. orbital_dynamics optimizer_test, certificate, output_budget, certificate fixture tests: 81 pass.
## Oracle
`tools/oracle check`: identical to integration (395 files).
## Out-of-scope edits
orbital_artifact (new module), `Schema.Report` and `ArtifactObservations.LocalSearchOptimizationCertificate` alias repoints in orbital_dynamics.
## Bugs logged
None.
## Decisions logged
DEC-E4b-1 .. DEC-E4b-3.
## Follow-ups / notes for downstream
- `Schema.Report` can now move to the artifact kernel (its only blocker is gone).
- Optimization test files in orbital_dynamics stay until Schema moves.
- E4c: residual core now holds only OrbitData (E4a), ModelValidation, RuntimeTelemetry.
