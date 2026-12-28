# orbital_activity

Namespace `Orbital.Activity`.

The planned-activity model and the vocabulary every operations package shares: the typed activity struct with its optional facets, the activity lifecycle, and the lower layer of the timeline vocabulary (rows, integrity, preservation, revision identity) that normalisation and the lifecycle need. The timeline operations live in `orbital_timeline`.

## Main modules

- `Orbital.Activity`: the typed activity and its constructors
- `Orbital.Activity.Facets` and the facet modules (`Contact`, `Link`, `Observation`, `Resource`, `ThermalPointing`)
- `Orbital.Activity.Lifecycle`, `Orbital.Activity.Timeline.Normalize`, `Orbital.Activity.TemplateCatalog`
- `Orbital.Activity.ContactDirection`

## Shadow observation research

[Shadow observation specification](../orbital_resources/docs/shadow_observation.md)

The study uses observation lifecycle and payload preconditions. A clear summary alone grants no authority.

## Workspace dependencies

`orbital_artifact`, `orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Activity.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_activity
cd packages/orbital_activity && mix test
```
