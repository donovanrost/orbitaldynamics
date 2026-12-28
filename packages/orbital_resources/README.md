# orbital_resources

Namespace `Orbital.Resources`.

Planning-grade spacecraft resources: summaries, projections over selected activities, battery and data-recorder state traces, candidate filtering and subsystem model capability records.

## Main modules

- `Orbital.Resources.ResourceSummary`, `ResourceProjection`, `ResourceStateTrace`, `ResourceFilter`
- `Orbital.Resources.SubsystemModel`

## Shadow observation research

[Shadow observation specification](docs/shadow_observation.md)

The [host-only replay](docs/shadow_decision_contract.md) checks shadow decisions
against hand labels and independent ground facts. The study’s ground check
compares battery and recorder reserves with unconstrained trace evidence
before saturation.

## Workspace dependencies

`orbital_activity`, `orbital_governance`, `orbital_link`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Resources.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_resources
cd packages/orbital_resources && mix test
```
