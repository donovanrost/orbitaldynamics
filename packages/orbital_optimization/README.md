# orbital_optimization

Namespace `Orbital.Optimization`.

Optimisation primitives: deterministic comparison and Pareto ranking, bounded local search with explainable neighbourhoods and executable exact-enumeration certificates, and grid/local/Monte Carlo search.

## Main modules

- `Orbital.Optimization.Comparison`
- `Orbital.Optimization.LocalSearch`, `LocalSearchCertificate`
- `Orbital.Optimization.Search.Grid`, `Search.Local`, `Search.MonteCarlo`

## Deterministic generation

Mix builds the [search adapter](native/search) alongside ranking. The
[host crate](../../crates/orbital_optimization_search/src/lib.rs) takes up to
32 stepped axes per call. Grid expansion uses bounded pages of indices.
Elixir retains validation, IDs, burns, callbacks, Monte Carlo and the eager
scenario list. Certificate and campaign trace checks call the scalar
reference. See [numeric limits and verification](../../docs/rust.md#deterministic-search-generation).

## Local search arithmetic

Mix builds the [ranking adapter](native/ranking) with Rust 1.91 or later.
The [host library](../../crates/orbital_optimization_ranking/src/lib.rs)
sums normalized terms in byte order and ranks a neighborhood after feasibility
evaluation. The seed is first in generation order. An ineligible seed still
has score deltas, but no comparable improvement. The independent certificate
producer sums in map enumeration order, which can differ from name order
above 32 keys. Its budget and persisted format are unchanged.

Feasibility modules may implement `evaluate_batch/2` to process the scored
alternatives in generation order. Return one result per alternative and
preserve the first error of sequential evaluation. Modules with only
`evaluate/2` still receive one call per alternative after preparation.

Use matching 64-bit runtimes on all workers. See the [conversion profiles,
exceptional arithmetic and checks](../../docs/rust.md#candidate-ranking).

## Workspace dependencies

`orbital_artifact`, `orbital_astro`, `orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Optimization.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_optimization
cd packages/orbital_optimization && mix test
```
