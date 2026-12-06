# orbital_lineage

Namespace `Orbital.Lineage`.

The generic lineage engine: how the reports of an upstream family are collected, summarised, projected, turned into risks, branches, review rows and handoff rows. A family is described as data by the package that owns it; this package knows no family. See `refactor/LINEAGE_GUIDE.md`.

## Main modules

- `Orbital.Lineage` and `Lineage.Profile` (the vocabulary an engine run is parameterised with)
- `Orbital.Lineage.Collect`, `Summary`, `Project`, `Provenance`, `Risk`, `Context`, `Branch`, `Rows`
- `Orbital.Lineage.Match`, `Flags`, `Aggregate`: declarative helpers

## Workspace dependencies

`orbital_artifact`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_lineage
cd packages/orbital_lineage && mix test
```
