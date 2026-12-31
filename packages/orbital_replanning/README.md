# orbital_replanning

Namespace `Orbital.Replanning`.

Campaign replanning: V2 rolling repair and V3 strategy branches, branch generation, refresh, comparison and their request/report contracts.

Mix builds the [repair scorer](../../docs/rust.md#repair-objectives) with
Rust 1.91 or later. Elixir filters offers and projects their evidence.
[Host Rust](../../docs/rust.md#replacement-ranking) ranks each eligible set
before Elixir records a decision and advances to the next activity. A
separate call scores the completed repair. See the
[standalone example](../../examples/replanning_repair_consumer/README.md).

Strategy prepares repairs and policy evidence in branch order, then uses
[Campaign scoring](../../docs/rust.md#strategic-branch-scoring) once for
the ordinary rows. Replanning ranks the resulting branches, applies
eligibility and builds comparison, review and handoff artifacts.

## Main modules

- `Orbital.Replanning`: `repair/1`, `strategy/1` entry points
- `Orbital.Replanning.Branch*` (candidate plans, refresh, comparison)
- Builds on `orbital_replanning_evidence` (source reports, pressure branches, feedback events)
- `mix orbital.replanning.lint`, `mix orbital.replanning.run`

## Workspace dependencies

`orbital_campaign`, `orbital_replanning_evidence`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Replanning.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_replanning
cd packages/orbital_replanning && mix test
```
