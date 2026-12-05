# OrbitalCore (residual)

What remains of the original core after node E3 dissolved it into `orbital_foundation`,
`orbital_astro` and `orbital_events`: `OrbitData.*`, `Search.*`, `Optimizer.*`, `ModelValidation.*`
and `RuntimeTelemetry`. Nodes E4a, E4b and E4c move these out and delete the package.

Modules keep the `OrbitalDynamics.*` namespace until the rename barriers. Depends on
`orbital_astro` and `orbital_foundation`; the scenario task supervisor is started by
`orbital_astro`'s application.

```sh
tools/gate orbital_core
cd packages/orbital_core && mix test
```
