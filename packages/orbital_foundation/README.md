# orbital_foundation

Namespace `Orbital.Foundation` (after the rename barrier; modules are still `OrbitalDynamics.*`).

Math, time, frames, state vectors, trajectories, pointing, spacecraft, impulsive maneuvers,
`SurfaceSite`, `ContactDirection`, `Units` and `Arguments`. Moved out of `orbital_core` by node E3.

Depends on: orbital_artifact.

```sh
tools/gate orbital_foundation
cd packages/orbital_foundation && mix test.fast
```
