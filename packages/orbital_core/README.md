# OrbitalCore

The orbital mechanics base of the Orbital Dynamics
libraries: the modules below operations planning, with no dependency on the
other packages.

| Layer | What it holds |
|---|---|
| foundation | Math, time, frames, state vectors, identifiers and generic artifact validation |
| dynamics | Environment models, force models, propagators, scenarios, orbit data and model validation records |
| analysis | The event search engine, detectors and event catalog, spherical geometry, search and optimization |

Modules keep the `OrbitalDynamics.*` namespace. The application starts
`OrbitalDynamics.ScenarioSupervisor`, the task supervisor scenario and study
runs use. `orbital_planning` and `orbital_mission_analysis` build on this package and
`orbital_dynamics` builds on all of them.

## Verification

```sh
mix test.fast
mix test
mix orbital.layers
```

`mix precommit` compiles with warnings as errors, formats, checks the layering
in `layers.exs` and runs `mix test.fast`. Each layer may depend only on itself
and the layers below it, and the top-level namespaces inside a layer may not
depend on each other in a cycle.
