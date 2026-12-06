# orbital_governance

Namespace `Orbital.Governance`.

Planning governance: shared policy classification, authority contexts, artifact-only maneuver review and the policy-bundle export.

## Main modules

- `Orbital.Governance.Policy`
- `Orbital.Governance.AuthorityContext`
- `Orbital.Governance.ManeuverReview`
- `mix orbital.policy.export`

## Workspace dependencies

`orbital_activity`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Governance.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_governance
cd packages/orbital_governance && mix test.fast
```
