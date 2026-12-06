# orbital_resources

Namespace `Orbital.Resources` (modules still carry their `OrbitalDynamics.*` names until the R2 rename; see `refactor/renames/orbital_resources.exs`).

`ResourceSummary`, `ResourceFilter`, `ResourceProjection`, `ResourceStateTrace` and `SubsystemModel` with their specs.

Depends on: orbital_activity, orbital_governance, orbital_link.

```sh
tools/gate orbital_resources
cd packages/orbital_resources && mix test.fast
```
