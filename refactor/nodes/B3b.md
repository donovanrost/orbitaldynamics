# B3b Split the mission-analysis family
Status: DONE
## What changed
- New packages: `orbital_reflector` (Illumination, ReflectedBeam, BeamIntervals), `orbital_mission_reference` (reference app, studies, validation data, mission tasks, plan revision, operations, Orekit baseline checks, scaling/benchmark inputs), `orbital_mission_verification` (PlanValidation + `validate` task), `orbital_bench` (dev-only: assessment/maintenance/workload benchmarks, dev/ scripts, cross-check tests). The engine keeps the rest, plus resolution_study, trade_study, SampledScreen and the two scheduler quality-case fixtures. See DEC-B3b-1..6.
- Engine decoupling: `Path.Check.interval_proofs/4` optional callback (ReflectedBeam implements, RefinedScreen consumes); `SampledScreen`/`RefinedScreen` use `PairScreen.module_for` instead of model-name lists; new engine `Path.Clearance`.
- Verification has its own `CommandLimits` and `OutputDirectory` (parity test in bench).
- Layers files rewritten for all packages; packages.exs transitional edges; planning's test-only edge now targets reference + verification; dynamics (test) and workbench depend on reference; oracle jobs and mix.exs point at orbital_mission_reference.
- Renames maps: `refactor/renames/{orbital_reflector,orbital_mission_reference,orbital_mission_verification,orbital_bench}.exs`. Scripts: `refactor/scripts/B3b/`.
- Merged decomp/integration (A1) into the branch; no conflicts.
## Gate
`tools/gate orbital_core orbital_mission_analysis orbital_reflector orbital_mission_reference orbital_mission_verification orbital_bench`: PASS (37 steps) before and after the A1 merge.
## Targeted tests
Full `mix test`: engine 137, reference 166, bench 90 (was 89 plus the new parity test), reflector 2 (new), verification 2 (new). 137+166+89 = 392, the former MA suite. planning mission_analysis 14, dynamics distributed_study_runner 3. Workbench not run.
## Oracle
`tools/oracle check`: identical to integration (395 files); the only error is the pre-existing `study_mission_plan_checkout`.
## Out-of-scope edits
apps/orbital_workbench mix.exs and workbench_test; orbital_dynamics mix.exs and distributed_study_runner_test; orbital_planning mix.exs and command_delivery_test; tools/orbital_oracle (jobs.ex, mix.exs, README).
## Bugs logged
None.
## Decisions logged
DEC-B3b-1..6. No oracle_expected entries (no shape change).
## Follow-ups / notes for downstream nodes
- Deviations from PLAN: studies all stay in reference (reflector has no priv); AttitudePathCheck/BaselineCheck/WheelCheck/VerificationBaseline are in reference, not verification; ConstellationBenchmark/Scaling and ReactionWheelQualityCases are in reference.
- Verification has no engine-free test beyond unit tests; cross-check tests are in bench.
- Docs (`docs/mission_planning`) not repartitioned. orbital_planning still has test-only transitional edges to reference/verification until command_delivery_test moves.
- Workbench not compiled/tested after the dep change beyond mix.exs edit.
- E3: replace transitional orbital_core edges of the four new packages.
