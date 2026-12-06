# orbital_timeline

Namespace `Orbital.Timeline` (modules still carry their `OrbitalDynamics.*` names until the R2 rename; see `refactor/renames/orbital_timeline.exs`).

Operational timelines: the `Timeline` facade, `Diff`, `Transition`/`TransitionApplication`, `TransitionIntegrity`, `Publication`, `RevisionReplay`, the timeline artifact specs, and `TimelineFeedback` reconciliation.

Depends on: orbital_activity, orbital_governance.

```sh
tools/gate orbital_timeline
cd packages/orbital_timeline && mix test.fast
```
