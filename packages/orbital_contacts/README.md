# orbital_contacts

Namespace `Orbital.Contacts` (modules still carry their `OrbitalDynamics.*` names until the R2 rename; see `refactor/renames/orbital_contacts.exs`).

Ground network and contact planning: `StationCalendar` (reservations, holds, counteroffers), `ContactFilter`, `ContactContention`, `ContactAllocation`, `ContactIntent`, `CommandWindow`, `LinkCapacity` and the relay data path, with their specs. Test-only deps on orbital_mission_reference and orbital_mission_verification serve `command_delivery_test` (transitional).

Depends on: orbital_resources.

```sh
tools/gate orbital_contacts
cd packages/orbital_contacts && mix test.fast
```
