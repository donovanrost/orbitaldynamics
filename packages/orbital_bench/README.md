# orbital_bench

Dev/test-only package: constellation assessment, maintenance-work and service-workload benchmarks,
their mix tasks, the `dev/` benchmark and verification scripts, and the cross-check tests that run
the reference app's plans through the independent checker (`plan_validation/*`, operations,
checkpoint and revision tests that need `PlanValidation`). Reuses the reference app's shared test
fixture from `../orbital_mission_reference/test/support`.

Namespace after the rename barrier: `Orbital.Bench`. Depends on every mission-analysis package.

```sh
tools/gate orbital_bench
cd packages/orbital_bench && mix test
```
