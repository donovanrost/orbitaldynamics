# orbital_contacts

Namespace `Orbital.Contacts`.

Ground network and contact planning: station calendar (reservations, holds, counteroffers), contact filtering, contention, allocation, intent, command windows, link capacity and the relay data path, with their artifact specs.

## Main modules

- `Orbital.Contacts.GroundNetwork.StationCalendar`, `ContactFilter`
- `Orbital.Contacts.ContactPlanning.ContactAllocation`, `ContactContention`, `ContactIntent`, `CommandWindow`, `LinkCapacity`
- `Orbital.Contacts.ContactIdentity`, `ContactNormalization`, `ProviderResult`

## Workspace dependencies

`orbital_resources`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Contacts.ArtifactCatalog`, the contract modules this package owns.

Tests that need the reference mission and the plan checker (command delivery) live in `orbital_bench`, which may depend on every package.

## Tests

```sh
tools/gate orbital_contacts
cd packages/orbital_contacts && mix test.fast
```
