# C5c Spec migration: contact / station / command-window / link / relay / provider artifacts
Status: PARTIAL (11 of 28 batch artifacts converted, 1 of them bridged; contact_allocation_report pilot not yet moved)

## What changed
Specs live beside the producers in packages/orbital_planning/lib/orbital_dynamics/communications/ (modules keep the `OrbitalDynamics.*` prefix) and are registered in `OrbitalDynamics.Planning.ArtifactCatalog`; the old registry contract modules, report validators and (where unshared) schema routers / JSON-schema modules were deleted. Where other artifacts' hand validators call the old entry points (`CommandWindowValidation`, `ContactReportValidation`, `LinkCapacityValidation`, `ProviderCounterofferValidation`, `ContactIntentValidation`, `ContactIntentContracts`, `ProposedContactContracts`, `DownlinkLinkBudget.ContractChecks`) these became thin facades over `Orbital.Artifact.Catalog.validate_embedded/4`.

Shared pieces:
- `OrbitalDynamics.Communications.SpecFragments.*` (planning): the policy/activity fragments of the contact_allocation_report pilot, now shared by every C5c spec (DEC-C5c-2).
- `OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferRow` / `ProviderCounterofferDerivations`: row fragment and row-derived value helpers of the four counteroffer specs.
- Moved to planning with the same module name/path: `Contracts.FilterReportCountContracts`, `Contracts.StationCalendarContactCountContracts`, `Contracts.ContactIntentSummaryContracts`, `Contracts.ContactIntentRoutingContracts`.
- `Spec.Types.resolve_const/1` accepts `{:source, {m, f, a, key}}` (orbital_artifact).
- planning `.formatter.exs` imports orbital_artifact; layers.exs gains `orbital_dynamics/contracts`.

## Per artifact
| artifact | spec module (orbital_planning unless noted) | bridged? | old modules deleted | equivalence |
|---|---|---|---|---|
| command_window_report.v1 | Communications.CommandWindow.ReportSpec | no | CommandWindowRegistryContracts, ReportContracts, CapabilityContext, Schema.CommandWindowReportJsonSchema (+router/dispatch clauses) | 0 unexpected |
| contact_filter_report.v1 | Communications.ContactFilter.ReportSpec | no | ContactFilterRegistryContracts | 0 unexpected |
| relay_data_path_summary.v1 | Communications.LinkCapacity.RelayDataPathSummarySpec | no | registry, SummaryContracts, Schema.RelayDataPathSummaryJsonSchema (+router/dispatch/provider) | 0 unexpected |
| provider_counteroffer_{report,review_summary,import_readiness_summary,plan_impact_summary}.v1 | Communications.StationCalendar.ProviderCounterofferXxxSpec | no | registry, ReportContracts, SummaryContracts, 3 Schema modules, router clause | 0 unexpected |
| downlink_link_budget.v1 | Communications.DownlinkLinkBudget.Spec (semantic check = producer replay `validate_artifact/1`) | no | Contract (hand registry) | 0 unexpected (base artifact checked in as `.base.json`: study_results holds no real instance) |
| proposed_contact.v1 | OrbitalDynamics.CampaignPlanner.ProposedContactSpec (orbital_dynamics, producer is campaign code; registered in CentralCatalog) | no | ProposedContactRegistryContracts, router clauses | 0 unexpected |
| contact_intent.v1 | Communications.ContactIntent.Spec | no | ContactIntentRegistryContracts, ContactPlanningPropertyRouter/Dispatch | 0 unexpected |
| contact_intent_summary.v1 | Communications.ContactIntent.SummarySpec | BRIDGED to `ContactIntentSummaryContracts.validate_summary/3` (moved to planning, trimmed 644 -> 371 lines to cross-field checks) | registry | 0 unexpected |

## Not done (remaining for a follow-up C5c run)
contact_allocation_report.v1 (bridge to ContactAllocationValidation still in orbital_dynamics; fragments already moved), contact_allocation_{summary,capacity_pack_summary,provider_reservation_request_summary,reservation_conflict_summary,station_pressure_summary}.v1, contact_contention_{report,resolution_report,resolution_summary}.v1, link_capacity_{report,summary}.v1, station_calendar_{report,provider,precedence_summary}.v1, station_reservation_{report,review_summary,hold_summary,hold_import_readiness_summary}.v1. Suggested route: `refactor/scripts/C5c/gen_spec.sh` + `record_snapshot.exs` (post-R1 variants of the C2 scripts), `git mv` the old contract modules to planning and bridge where a split does not fit.

## Gate / tests / oracle
- Gate: `tools/gate orbital_planning` PASS (13 steps) after DEC-C5c-4; later commits changed only specs/tests and were re-checked with targeted tests (gate not re-run after the last trim).
- Tests: `test/orbital_dynamics/artifact_spec/c5c_equivalence_test.exs` (schema equality, catalogue agreement, snapshot equivalence for all 11 specs), contact_intent / contact_filter / contact_allocation / command_window / downlink tests; `schema` + `artifact_spec` + `communications` dirs ran 1542/1552 before fixes: BUG-C1-1 (known), the findings fixed (sorted limits, optional issue_type, two message assertions: `must be a binary` -> `must be a string`, duplicate `must be a map` now reported once), and two timeouts under machine load in CampaignStrategyProducedSurfaceContractsTest (not re-run alone).
- Oracle: `tools/oracle check`: 16 files differ, all `schemas/*.schema.json` declared in oracle_expected.md (C5c); no runtime output change.
- Contract tests were not moved into orbital_planning: they exercise `OrbitalDynamics.Schema` and study_results (top package); the new equivalence tests stay in orbital_dynamics for the same reason.

## Shared pieces left for C6
- Schema-side modules still referenced by other artifacts: `FilterResourcePropertyRouter`/`FilterReportPropertyDispatch` (resource_filter_report), `ContactIntentJsonSchema` + `ContactIntentCapabilityContext` + `ContactIntentSummaryJsonSchema` (campaign_plan row providers), `ProposedContactJsonSchema` (campaign providers), `DownlinkLinkBudgetJsonSchema` (embedding schemas), `ContactFilterReportJsonSchema`/`ContactFilterCapabilityContext` (shared router with resource filter).
- `ContactFilterReportContracts` and `SuppressedCandidateContracts` (also used by candidate_refresh / resource filter).
- Duplicate fragments: `SpecFragments.*` vs whatever C5b creates for policy/activity.
- `CentralCatalog` still holds ProposedContactSpec (no dynamics-side catalogue yet).

## Bugs / decisions
DEC-C5c-1 (const on model_limits/assumptions), DEC-C5c-2 (shared fragments), DEC-C5c-3 (counteroffer `source` string). Schema type fixes for contact_intent and proposed_contact are listed in oracle_expected.md (C5c entry).
