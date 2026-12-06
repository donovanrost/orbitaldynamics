# orbital_link

Namespace `Orbital.Link`.

Communications link budgets: deterministic point-geometry budgets for a fixed one-way downlink mode.

## Main modules

- `Orbital.Link.DownlinkLinkBudget`

## Workspace dependencies

`orbital_artifact`, `orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Link.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_link
cd packages/orbital_link && mix test.fast
```
