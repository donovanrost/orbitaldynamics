# orbital_astro

Namespace `Orbital.Astro`.

Astrodynamics: environment and frame providers, force models, the propagator behaviours and registry, scenarios and the concurrent scenario runner, surface-site access geometry and spherical-scene helpers. Starts `Orbital.Astro.ScenarioSupervisor`.

## Main modules

- `Orbital.Astro.Scenario`, `Orbital.Astro.ScenarioRunner`, `Orbital.Astro.ScenarioSupervisor`
- `Orbital.Astro.Propagator`, `Orbital.Astro.BatchPropagator` and the `Propagators.*` implementations (`TwoBody`, `J2`, `J2Drag`, ...)
- `Orbital.Astro.Environment`, `FrameTransform`, `ForceModels.*`
- `Orbital.Astro.AccessGeometry`, `SphericalScene`, `InputIntegrity`

## Workspace dependencies

`orbital_assurance`, `orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Astro.ArtifactCatalog`, the contract modules this package owns.
- Provides `:model_validation_providers`: `Orbital.Astro.Propagators.ValidationRecords`.
- Consumes `:propagator_backends`: backend descriptors (`name`, `module`, `validation_id`, ...) read by `Orbital.Astro.Propagators.Registry`.

## Tests

```sh
tools/gate orbital_astro
cd packages/orbital_astro && mix test.fast
```
