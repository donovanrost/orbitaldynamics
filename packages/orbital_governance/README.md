# orbital_governance

Namespace `Orbital.Governance` (modules still carry their `OrbitalDynamics.*` names until the R2 rename; see `refactor/renames/orbital_governance.exs`).

`Policy` (bundles, selectors, decisions, escalation; bundles are data in `priv/policy_bundles`), `AuthorityContext`, the approval requirement checks, and the `ManeuverReview` recommendation and report specs (parked here until the review package exists). Provides the `policy.export` mix task.

Depends on: orbital_activity (policy rules match activities).

```sh
tools/gate orbital_governance
cd packages/orbital_governance && mix test.fast
```
