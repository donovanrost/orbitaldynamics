# orbital_contacts

Namespace `Orbital.Contacts`.

Ground network and contact planning: station calendar (reservations, holds, counteroffers), contact filtering, contention, allocation, intent, command windows, link capacity and the relay data path, with their artifact specs.

## Station height and visibility

For Earth stations, supply `SurfaceSite.altitude_km` as height above the
WGS-84 ellipsoid in kilometres. Heights below the ellipsoid are negative.
Convert heights relative to mean sea level before constructing the site.
Geometric elevation uses the local horizontal at the station position. This
calculation omits refraction, terrain and horizon dip. See the
[station frame](../orbital_astro/README.md#equinox-orbit-relative-and-station-frames) for the coordinate convention.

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
cd packages/orbital_contacts && mix test
```

## Link-derived contact capacity

Attach a validated `downlink_pass_capacity.v1` under `"downlink_pass_capacity"`
on a downlink candidate. Link capacity and allocation use its supported bits
converted to decimal MB (8,000,000 bits/MB). A single reported pass data rate
is the supported bits divided by the full contact duration. Allocation preserves
the artifact and its disjoint playback intervals. The contact identity, spacecraft,
station, window revision and exact interval must match. A stale attachment raises.
Historical point budgets remain available to contacts without an integrated pass.

After `ContactAllocation.allocate_contacts/2`, pass its list of allocated contacts
for one spacecraft to `Orbital.Link.PassCapacity.recorder_rows/1`. Use the result
as the recorder's `downlink_contacts`. The recorder computes delivered bits from
available data, transmit mode and read bandwidth. For campaign hard feasibility,
supply `downlink_pass_capacity` on the alternative and bind its exact artifact ID
in the registry's existing `downlink_link_budget_id` slot.
