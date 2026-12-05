# orbital_astro

Namespace `Orbital.Astro` (after the rename barrier; modules are still `OrbitalDynamics.*`).

Environment providers, force models, frame transforms, propagators and the propagator registry
(`:propagator_backends` application environment), scenarios and the scenario runner,
`SphericalScene`, `AccessGeometry`, `InputIntegrity`, and the OTP application that starts
`OrbitalDynamics.ScenarioSupervisor`. Moved out of `orbital_core` by node E3.

Depends on: orbital_foundation.

```sh
tools/gate orbital_astro
cd packages/orbital_astro && mix test.fast
```
