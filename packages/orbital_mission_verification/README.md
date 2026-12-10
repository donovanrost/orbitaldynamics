# orbital_mission_verification

Namespace `Orbital.MissionVerification`.

The independent N-version plan checker and its `orbital.mission.validate` task. It depends on no engine or reference module, so the package graph enforces its independence; cross-check tests that run engine and checker together live in `orbital_bench`.

## Main modules

- `Orbital.MissionVerification.PlanValidation.Checker`, `Reader`, `Report`
- `PlanValidation.Battery`, `Coverage`, `Thermal`, `Wheels`, `Commands`, `ResourceTimeline`, ...
- `mix orbital.mission.validate`

## Workspace dependencies

`orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_mission_verification
cd packages/orbital_mission_verification && mix test
```

`Orbital.MissionVerification.PlanValidation.Budget.verify(inputs, report, budget)` checks an authored study budget against saved recorder samples, contact bindings and independently inverted FIFO curves.
