# orbital_resources

Namespace `Orbital.Resources`.

Planning-grade spacecraft resources: summaries, projections over selected activities, battery and data-recorder state traces, candidate filtering and subsystem model capability records.

## Main modules

- `Orbital.Resources.ResourceSummary`, `ResourceProjection`, `ResourceStateTrace`, `ResourceFilter`
- `Orbital.Resources.SubsystemModel`

## Workspace dependencies

`orbital_activity`, `orbital_governance`, `orbital_link`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Resources.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_resources
cd packages/orbital_resources && mix test.fast
```
