# orbital_contacts

Namespace `Orbital.Contacts`.

Ground network and contact planning: station calendar (reservations, holds, counteroffers), contact filtering, contention, allocation, intent, command windows, link capacity and the relay data path, with their artifact specs.

## Contact contention

`ContactContention.annotate_contacts/2` sends valid windows to the
[host library](../../crates/orbital_contacts_contention/src/lib.rs) together.
A window joins a component when it starts before the latest end. Spacecraft
components must span multiple station texts. Only positive windows count
toward timing metrics. Equal canonical keys appear in reverse input order
in a component.

`resolution_report/3` sends the prepared groups in one more dirty CPU call.
The caller chooses a rule, tie breakers and priorities. A repeated contact
ID blocks selection in its group. Otherwise the first ranked candidate is
recommended and the rest are deferred in order. The [standalone example](../../examples/contact_contention_consumer/src/main.rs)
passes that order into station packing. Use distinct string IDs throughout.
See [compatibility and replay](../../docs/rust.md#contact-contention).

## Reduced station capacity

`ContactAllocation.allocate_contacts/3` sends all eligible station groups to
[host Rust](../../crates/orbital_contacts_capacity/src/lib.rs) in one call.
Mix builds a separate capacity adapter alongside the network solver. No
network resource or provider connection is required. The [Cargo example](../../examples/contact_capacity_consumer/src/main.rs)
uses borrowed byte IDs and reads zero-based positions in recommendation order.

Only ground-station recommendations with a group ID and station fraction
strictly between zero and one participate. All such rows constrain the group
minimum, including rows absent from the recommendation. A missing requirement
uses the policy default or the row’s own capacity. Selected contacts go first,
then deferred contacts in the supplied order. Unknown IDs are skipped. A miss
does not stop later attempts. The sum may exceed the minimum by up to 1e-9
and reported unused capacity never goes negative.

Elixir keeps calendar filtering, priority policy, approvals and report assembly.
The packer makes no reservations. See [verification and rollback](../../docs/rust.md#station-capacity-packing).

## Network

The [standalone Rust example](../../examples/contact_network_consumer/README.md)
replays terminal competition, routing, bookings and a declared chain using the
[same host library](../../crates/orbital_contacts_network/src/lib.rs) as the
native adapter. Rebuild the plan locally on each worker from the same inputs.
Sessions and live plans have no checkpoint format. Retry a lost batch explicitly
with fresh bookings. Relay summaries can be rebuilt from saved evidence without
the original plan. See [verification and limits](../../docs/rust.md#contact-network).

`Orbital.Contacts.Network` assigns terminals to candidate links and routes
over the assigned intervals. An application with both packages can stream
[packed crosslink geometry](../orbital_events/README.md) into the optical
budget. Use stable string identifiers and seconds on one common time axis.

```elixir
alias Orbital.Contacts.Network
alias Orbital.Events.Crosslink

# tracks maps spacecraft ids to packed tracks on a shared grid.
# budget is a prepared Orbital.Link.Optical model.
optical =
  Crosslink.fleet(geometry, tracks, sky, columns: Network.columns(budget), defer: true, concurrency: 4)
  |> Network.optical(budget)

downlink = Network.rf(contact, range_km: 1200)
pools = Map.new(tracks, fn {id, _} -> {id, %{optical: 2, rf: 1}} end)
pools = Map.put(pools, "gateway", %{rf: 1})
plan = Network.assign(Stream.concat(optical, [downlink]), pools,
  acquisition_s: 5, bonus_ratio: 0.1, concurrency: 4)

Network.timeline(plan) |> Enum.take(10)
Network.path(plan, 60, "a", ["gateway"], metric: :widest, processing_s: 0.002)
snapshots = Network.snapshots(plan, 0..3600//10, ["gateway"], sources: ["a"])
Network.at(snapshots, 6, "a")

Network.deliver(plan, [%{id: "image", source: "a", destinations: ["gateway"],
  release_s: 30, deadline_s: 3600, bits: 80_000_000, bundle_bits: 1_000_000}])
```

For asymmetric terminals supply `{ab_model, ba_model}` or a function from
the ordered pair to models. Request the union of their columns. Rate segments
use scheduled net bits/s. Each direction uses the maximum sampled one-way
light time over the segment and its interpolation brackets. This bounds the
linear sample interpolant, with no guarantee on unsampled extrema. RF uses
bound pass segments or the supported point rate. Supply `light_s` or
`range_km` when the evidence lacks a slant range. For an external plan use
`Network.link("ab", "a", "b", :optical, [{0, 60, 1.0e9, 0.01}])` with
an optional reverse segment list. The tuple contains start, exclusive end,
rate and light time. Use one id per physical link, with sorted disjoint
segments in each direction. Gaps in both directions release the pair.

Fleet screening and refinement establish the complete set of geometric pairs
and their stable ids. With `defer: true`, assignment requests geometry columns
and duplex budgets for connected groups of windows as needed. The maximum
prepared net rate in each direction bounds every scheduled mode, including
interpolated transitions. A rejected bound stays infeasible until an endpoint
releases a terminal or an incumbent's score falls. Both trigger reconsideration.
A candidate must have exact service before it can hold terminals. The
`concurrency` option on assignment controls parallel evaluation of contenders
at the same time. A batch can evaluate some extra contenders.

A lazy plan retains the input tracks, sky and models. A declared chain may
need to evaluate skipped windows to distinguish missing service from service
denied by terminal contention. To release the inputs before assignment, use
`Enum.map(optical, &Network.resolve/1)` on each chunk and join the resulting
directional columns by link id in time order. Assign once across chunk seams
so that uninterrupted service pays acquisition only once.

### Assignment and routing conventions

* Separate optical and RF pools default to zero units. A duplex pair holds
  one unit at each end, including during acquisition. `fixed: [{"a", "b"}]`
  restricts optical pairs in either orientation. Pass the same list to
  `Crosslink.fleet/4` as `pairs:` to avoid screening or budgeting other pairs.
  After applying all simultaneous changes, greedy assignment repeatedly
  makes the highest-scoring feasible active link. The score is the sum of current directed
  rates times the link's `weights` entry (default one). A challenger must
  strictly exceed the weakest incumbent at each saturated endpoint after
  multiplying the incumbent by `1 + bonus_ratio` and adding `bonus_bps` and
  `switch_penalty_bps`. Equal candidates prefer the smaller id. This local
  policy can fall short of maximum-weight matching. Acquisition is paid once
  per make. A make must leave positive service time. Use `rf_acquisition_s`
  only for additional setup beyond any acquisition already in the RF budget.
* Snapshot costs sum light time and processing seconds per hop. Widest paths
  maximize the minimum rate, then minimize latency at that rate. A reverse
  multi-sink search updates incoming edges between epochs and runs a latency
  pass for each distinct optimal width. Results use 32 bytes per requested
  source and epoch. Batch increasing epochs to bound output memory. Use
  `path/5` to reconstruct a route at the source threshold. Following another
  node's independently widest next hop can give a slower route.
* Delivery searches future contacts with waiting. Each bundle serializes
  continuously across adjacent rate intervals, incurs the largest light time
  encountered, and finishes processing before forwarding. Only a successful
  delivery books its actual transmission intervals. Each call starts with
  empty reservations. Earlier release wins, then higher priority, then smaller
  id. The final remainder may succeed even when full bundles miss the deadline.
  Mean latency weights received bundles by bits. Completion latency requires
  full delivery. Storage is unlimited. This is sequential planning with no
  global flow optimization, custody transfer or protocol overhead.
* The search uses spacecraft vertices and parallel contacts as in the
  [contact multigraph approach](https://ntrs.nasa.gov/citations/20230007392).
  The test uses [CCSDS 734.3-B-1, figures 3-2 through 3-4](https://ccsds.org/Pubs/734x3b1.pdf#page=20)
  as a contact plan. Only forward contacts 1, 5, 9 and 11 have listed ranges.
  Contacts 3 and 7 lack them. With zero processing, the derived arrivals via
  1 and 9 or via 5 and 11 are 1520 and 1590 seconds plus last-hop serialization.
  The test uses 1000 bytes at 1000 bytes/s. This is a routing example with
  explicit reservations, without full SABR procedures.
* `LinkCapacity.relay_data_path_summary(routes, network: plan)` evaluates each
  declared chain independently. Intermediate hops must be optical, and
  the last hop must use the exact named RF or optical ground contact. Supply
  `release_s` and positive integer `bits`. A whole row travels as one bundle.
  Rows report delivered bits, latency and ordered contact ids for successful
  hops. Missing directed service, unassigned service and insufficient capacity
  are distinct. A terminal conflict says nothing about geometric visibility.
  Direct downlinks can carry their own latency without a plan. Use
  `Network.deliver/3` for shared booking.

The native kernels require Rust 1.91 or later and build through Mix. From
`packages/orbital_dynamics`, run `mix run dev/network_bench.exs 100 8`.
The arguments select fleet size (100 or 1000 for a day, 6 for a year) and
worker count. Append `fixed` for the in-plane and adjacent-plane grid.
Times inside workers include queueing and overlap. The year joins five-day
track chunks before one assignment and delivery sweep, and batches snapshot
queries one day at a time.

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

## Optical gateways

Use [ground models](../orbital_link/README.md#optical-ground-links) and
[station tracks](../orbital_events/README.md#optical-station-geometry) on
the same time axis. For example, with an existing satellite fleet and
one station, a downlink-only service can share a plan with RF links.

```elixir
models = {downlink, nil}
scans = Crosslink.gateways(Crosslink.ground(0.2), satellites, %{"site" => station},
                           sky, columns: Network.columns(models), defer: true)
links = Network.gateways(scans, models, %{"site" => schedule})
plan = Network.assign(Stream.concat(links, rf_links), pools, acquisition_s: 5)
```

Use a pair function returning `{downlink, uplink}` for different models
per station. Gather the union of the geometry columns. If using a caller
background column, add it to each gathered scan before budget evaluation.
For a deferred scan, wrap its gather function to add the column.
Use unacquired geometry if assignment charges acquisition.

Gateway service is nominal mode rate times cloud-free probability.
Assignment, widest paths and booking all use this effective rate. The
deferred ceiling uses the maximum scheduled probability. Nonzero changes
preserve continuous service, while a blocked interval releases the link.
A clear-sky plan uses probability one. This expected-capacity approximation
cannot guarantee delivery of an individual bundle and excludes correlated
routing decisions. Use budget window expected bits to include clear-air
fades as well.

Terminal maps may use arbitrary atom keys. For a satellite with two optical
crosslink terminals and one dedicated ground terminal, use
`%{optical: 2, dte: 1, rf: 1}` and pass
`classes: %{gateway_link_id => {:dte, :optical}}` to `Network.assign/3`.
Classes are ordered like the link endpoints. Unspecified links use their
kind at both ends. Missing pools have zero capacity. The optical acquisition
policy still applies. See the [routing benchmark](../orbital_dynamics/dev/network_bench.exs)
with arguments `100 8 ground` for a mixed fleet.
