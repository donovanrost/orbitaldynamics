# Command delivery feasibility

`scheduling.command_delivery` adds explicit command prerequisites to service
planning. It applies to attitude planning studies and, through an optional
`scheduling` section on a reference mission manifest, to sampled plans without an
attitude study. Attitude planning takes `scheduling` only from its planning study
and rejects one on the manifest. It allocates contacts itself (below) and reuses the
`CommandWindow.report` contract for the allocated contacts; both reports are retained
under `scheduling_search.command_delivery`. No provider reservation, approval, radio
transmission or command execution occurs.

The configuration declares `time_scale`, `source_id`, `contacts`,
`station_calendar`, `requirements` and `receipts`. Contact rows use the repository
fields `id`, `type: "command"`, `scenario_id` (the mission asset),
`ground_station_id`, `starts_at_s`, `ends_at_s`, `source_window_id` and `score`.
At most 1000 contacts and 1000 calendar intervals are accepted, enough for
computed station contacts over a day-long, multi-spacecraft run. Calendar rows declare
station, positive start/end and `available`, `unavailable` or `maintenance` status.
The input contacts are declared access assumptions; a caller may compute them from
geometry, but this bridge does not check them against visibility.

Each prerequisite declares `request_id`, `minimum_contact_duration_s`,
`lead_time_s`, absolute `deadline_s` and eligible `contact_ids`. The list may be empty: no declared contact
can carry that command, so the request is withheld with reason
`no_eligible_command_contact`. A suitable
allocated contact must name the correct spacecraft, last long enough, finish by
the deadline, and finish at least the lead time before activity start. Physical
opportunities are clipped before shared scheduling, so every strategy uses the
same gate. Allocated contacts also reserve their spacecraft interval against
service/maintenance, unless the optional `service_blocking_asset_ids` lists the
spacecraft whose contacts block service; spacecraft left out of that list can serve
during a pass. Contact pointing, radio power and link reliability are not modeled by
this bridge. Delivery is direct: a command is on board the pass's own spacecraft when
the pass ends (`CommandDelivery.delivered_at/1`); relayed delivery over crosslinks is
not modeled.

Contacts are allocated before service search. A contact overlapping an unavailable or
maintenance calendar interval at its station is blocked. The rest are taken greedily by
priority (highest `score`, then earliest start, then id), and a contact is deferred only
when it overlaps an allocated contact at the same station or for the same spacecraft.
Conflicts are pairwise, so a chain of overlaps does not drop contacts that share nothing. This is deliberately conservative: an unused command
contact can consume capacity, and the bridge does not jointly optimize service
and network allocation or resize a contact. One contact may serve several prerequisites, as a pass uplinks a batch of
commands; per-contact uplink capacity is not modelled, so any number of
prerequisites can share a long-enough contact.
Half-open contact intervals permit adjacent reservations.

The boundary is the attitude study's horizon start or, for a sampled plan, the
earliest asset trajectory start. A planned contact before the current boundary
requires a receipt with
`request_id`, `asset_id`, `contact_id`, `source_id`, `delivered_at_s` and `kind`.
Delivery time must equal the eligible allocated contact's end and be no later
than the common boundary. `observed` is a declared fact, not authenticated
telemetry. Synthetic prediction and execution use visibly different kinds;
neither is promoted to an observation. Existing receipts cannot be edited or
dropped by an update. Closed requests leave current prerequisites while the
source-bound snapshot chain and execution update retain their history.

Receipts are unique by `(request_id, asset_id)`. If a skipped request moves to
another spacecraft, the first delivery remains in history and cannot authorize
the second spacecraft. Its own eligible delivery can be recorded alongside the
first. Skipping a service does not reallocate the station calendar.

`command_receipts` on an advance supplies these facts. Prediction and scripted
execution generate labeled synthetic receipts only from accepted parent contacts
and scheduled work. A past contact without a receipt cannot authorize future
service. Tentative service may consequently be withheld; exact protected work
cannot silently lose its prerequisite. A running segment uses the original full
activity start for lead-time checks and carries its receipt through completion.

Independent checks compare contact identities/times, station outages, shared
station/spacecraft conflicts, service overlap, deadline/lead-time feasibility,
receipt timing and parent-derived synthetic receipt history. They do not call the
allocator, prove allocation optimality, validate RF physics or establish delivery
truth. Rehashed missing-receipt and original-start/deadline mutations are rejected.

```sh
MIX_ENV=test mix orbital.mission.operations \
  --scenario priv/studies/command_delivery_operations.json --output-dir tmp/commands
MIX_ENV=test mix orbital.mission.validate \
  --operations-dir tmp/commands --output-dir tmp/commands_check
```

The synthetic case reserves a five-second command contact, checkpoints its
simulated delivery, continues the originally planned service and completes it.
Station IDs, contact durations, deadlines and lead times are examples, not
Reflect Orbital requirements.
