# D3a Pressure branches and events
Status: PARTIAL
## What changed
Migrated onto `Branch`/`Rows` declarations (family modules, old modules deleted): contact_filter, resource_filter, resource_projection, contact_contention (conflicts and resolutions), provider_reservation_request, and the contact allocation fanout plus both suppression modules (callback threading removed; the fallback `put_if_absent` chains are `Rows.fill_absent` tables).
Engine (`orbital_lineage`, +106/-8, 53 tests): `Branch.fragment/1` default, `metadata_from: :event`, list-of-events branches, `Rows.fill_absent/4`.
Shared: `Families.BranchRows`. Call sites repointed with `refactor/scripts/D3a/repoint.py`.
Lines (orbital_dynamics lib, vs integration): -2,362 / +1,626 (old CampaignPlanner modules 3,3K lines deleted; new family modules 1.5K).
## Gate
`tools/gate orbital_artifact` run (see final message).
## Targeted tests
132 passed (contention, resource_projection, filter, contact_allocation, provider_reservation, station_reservation campaign_planner tests). Known-failing `CampaignContactIntentsTest` (null `downlink_rate_mb_s`, BUG-INT family) unchanged.
## Oracle
`tools/oracle check`: identical to integration (397 files).
## Out-of-scope edits
None beyond call-site alias updates.
## Bugs logged
None.
## Decisions logged
DEC-D3a-1.
## Follow-ups
Not migrated (still callback-threaded, ~9K lines): station_calendar, objective_satisfaction, objective_tradeoff, score_term, timeline_pressure (+3 sub-modules), operational_feedback, downlink_constrained, contact_intent, constraint_*, mission_state_resource_constraint, derived_degraded/ground_network, operator_review/cadence_import_direct, and all `*_pressure_events` (events area untouched). Recipe: see ContactContention.Branches (two declarations, shared disambiguation) and ResourceProjection.Branches (multi-event branches). A branches registry waits for these.
