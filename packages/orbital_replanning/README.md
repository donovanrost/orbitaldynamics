# orbital_replanning

Namespace `Orbital.Replanning`.

Campaign replanning: V2 rolling repair and V3 strategy branches, branch generation, refresh, comparison and their request/report contracts.

## Main modules

- `Orbital.Replanning`: `repair/1`, `strategy/1` entry points
- `Orbital.Replanning.Branch*` (candidate plans, refresh, comparison)
- `mix orbital.replanning.lint`, `mix orbital.replanning.run`

## Workspace dependencies

`orbital_campaign`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Replanning.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_replanning
cd packages/orbital_replanning && mix test.fast
```
