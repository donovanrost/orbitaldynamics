# orbital_resources

Namespace `Orbital.Resources`.

Planning-grade spacecraft resources: summaries, projections over selected activities, battery and data-recorder state traces, candidate filtering and subsystem model capability records.

## Main modules

- `Orbital.Resources.ResourceSummary`, `ResourceProjection`, `ResourceStateTrace`, `ResourceFilter`
- `Orbital.Resources.SubsystemModel`

## Activity energy

Mix builds the mandatory [resources adapter](native/resources/src/lib.rs) with
Rust 1.91 or later and a host linker. ResourceStateTrace applies ordered
generation minus consumption in Wh after status checks. It reports both
unbounded residuals and the clamped charge state. Ignored activities apply
zero. See [standalone use and verification](../../docs/rust.md#lumped-battery-energy).

## Ordered projections

Campaign and Replanning call `ResourceProjection.report/3`. The same
[ordered batch](../../docs/rust.md#ordered-resource-projection) serves
`flow_report/3` and `roll_forward/3`. OTP sorts each history and supplies
decimal MB and consumption minus generation in Wh. A missing starting
state stays unknown. A missing capacity allows the corresponding known
state to evolve. No planned contact or approval confirms service.

## Shadow observation research

[Shadow observation specification](docs/shadow_observation.md)

The [host-only replay](docs/shadow_decision_contract.md) checks shadow decisions
against hand labels and independent ground facts. The study’s ground check
compares battery and recorder reserves with unconstrained trace evidence
before saturation.

## Workspace dependencies

`orbital_activity`, `orbital_governance`, `orbital_link`, `orbital_data_storage`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Resources.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_resources
cd packages/orbital_resources && mix test
```
