# orbital_foundation

Namespace `Orbital.Foundation`.

Domain-neutral astrodynamics primitives: vectors, quaternions, epochs, frames, state vectors, trajectories, orbit elements, pointing, spacecraft, surface sites, central-body constants, units and argument guards.

## Main modules

- `Orbital.Foundation.Vector3`, `Quaternion`, `Epoch`, `Frame`
- `Orbital.Foundation.StateVector`, `Trajectory`, `OrbitElements`
- `Orbital.Foundation.Spacecraft`, `SurfaceSite`, `CentralBody`, `Pointing`
- `Orbital.Foundation.Units`, `Arguments`, `RuntimeTelemetry`

## Workspace dependencies

`orbital_artifact`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_foundation
cd packages/orbital_foundation && mix test.fast
```
