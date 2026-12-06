# orbital_link

Namespace `Orbital.Link` (modules still carry their `OrbitalDynamics.*` names until the R2 rename; see `refactor/renames/orbital_link.exs`).

`Communications.DownlinkLinkBudget` and its spec. The future home of radio/antenna component models.

Depends on: orbital_artifact, orbital_foundation.

```sh
tools/gate orbital_link
cd packages/orbital_link && mix test.fast
```
