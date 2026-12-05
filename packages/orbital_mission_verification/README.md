# orbital_mission_verification

The independent N-version plan checker (`PlanValidation.*`) and its `orbital_dynamics.mission.validate`
task. It depends on no engine or reference module, so the package graph enforces its independence;
it carries its own `PlanValidation.CommandLimits` and `OutputDirectory` instead of sharing the
engine's. Cross-check tests that run the engine and the checker together live in `orbital_bench`.

Namespace after the rename barrier: `Orbital.MissionVerification`. Depends on: orbital_core
(transitional; the foundation package replaces it at E3).

```sh
tools/gate orbital_mission_verification
cd packages/orbital_mission_verification && mix test.fast
```
