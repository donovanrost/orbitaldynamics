# orbital_optimization

Namespace `Orbital.Optimization`.

Optimisation primitives: deterministic comparison and Pareto ranking, bounded local search with explainable neighbourhoods and executable exact-enumeration certificates, and grid/local/Monte Carlo search.

## Main modules

- `Orbital.Optimization.Comparison`
- `Orbital.Optimization.LocalSearch`, `LocalSearchCertificate`
- `Orbital.Optimization.Search.Grid`, `Search.Local`, `Search.MonteCarlo`

## Workspace dependencies

`orbital_artifact`, `orbital_astro`, `orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Optimization.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_optimization
cd packages/orbital_optimization && mix test.fast
```
