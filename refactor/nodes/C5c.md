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

# C5c2: finish the contact / station / link spec migration
Status: DONE (all 17 remaining artifacts are spec-backed; every one bridged, inner validators untrimmed, see DEC-C5c2-4). With C5c1 all 28 batch artifacts are converted.

## What changed
- Specs live in `packages/orbital_planning/lib/orbital_dynamics/communications/{contact_allocation,contact_contention,link_capacity,station_calendar}/` and are registered in `Planning.ArtifactCatalog`; the ten old registry modules, the per-artifact JSON-schema modules and the router/dispatch clauses were deleted (the registry entries left `CentralCatalog`).
- Vocabularies and model limits come from the producers' `capabilities/0` (`refactor/scripts/C5c/sourceify.py` did the literal-to-source rewrite; accidental value matches such as `clear/review_required` were reverted to literals).
- The five contact_allocation summaries share the pilot's `ReportSpec.Rows` / `ReducedCapacityPackGroups` (the pilot moved from orbital_dynamics to `Communications.ContactAllocation.ReportSpec`, C2 bridge removed from orbital_dynamics; it now bridges to the moved validator).
- Moved to orbital_planning with the same module name/path (`contracts/`): ContactAllocation{Validation,ReportContracts,SummaryContracts,*SummaryContracts,CapabilityContext}, PriorityOverrideContracts, ContactContention{Report,ResolutionSummary}Contracts, ContactContentionCapabilityContext, ContactReportValidation, LinkCapacity{Validation,Report,Summary}Contracts, StationCalendar{Handoff,PrecedenceSummary,ProviderContention,Provider,Report}Contracts, StationCalendarCapabilityContext, StationReservation{Validation,Report,Summary}Contracts.
- Facades (`ContactAllocationValidation`, `StationReservationValidation`, `LinkCapacityValidation`, `ContactReportValidation`) validate through `Orbital.Artifact.Catalog.validate_embedded/4`; their `semantics`/`*_semantics` functions are what the spec bridges call. `require_fields` and registry lookups are gone from all four.
- `Spec.Types.resolve_const/1` stringifies nested atoms (DEC-C5c2-3).
- BUG-INT-3 fixed: the `ContactAllocationReport` fragment inside `candidate_refresh_spec` required `station_calendar_report`, `contact_filter_report`, `contact_contention_report` and `contact_contention_resolution_report`; the embedded validation never required them. They are optional there. `ContactAllocationValidation.validate_optional_report/2` and `_at/3` keep the hand validator (as before). RepairCandidateRefreshSourceReportsTest: 16/16.

## Per artifact (all spec modules `OrbitalDynamics.Communications.*`, orbital_planning, bridged; equivalence 0 unexpected, test `c5c_equivalence_test.exs`, snapshots `test/fixtures/equivalence/<name>.json`)
Lines removed from the old validators: the `require_fields` + registry `required_fields` lookup in each facade (about 10 lines per facade, 4 facades) and the JSON-schema `assumptions` hooks of the capability contexts; the inner primitive pipelines were NOT trimmed (they are still called directly by the unconverted campaign validators). 0 lines removed from the inner `*Contracts` modules.

| artifact | spec | bridge target |
|---|---|---|
| contact_allocation_report.v1 | ContactAllocation.ReportSpec | ContactAllocationValidation.semantics (moved from orbital_dynamics) |
| contact_allocation_summary.v1 | ContactAllocation.SummarySpec | same |
| contact_allocation_reservation_conflict_summary.v1 | ContactAllocation.ReservationConflictSummarySpec | same |
| contact_allocation_station_pressure_summary.v1 | ContactAllocation.StationPressureSummarySpec | same |
| contact_allocation_capacity_pack_summary.v1 | ContactAllocation.CapacityPackSummarySpec | same |
| contact_allocation_provider_reservation_request_summary.v1 | ContactAllocation.ProviderReservationRequestSummarySpec | same |
| contact_contention_report.v1 / resolution_report.v1 / resolution_summary.v1 | ContactContention.{ReportSpec,ResolutionReportSpec,ResolutionSummarySpec} | ContactReportValidation.*_semantics |
| link_capacity_report.v1 / summary.v1 | LinkCapacity.{ReportSpec,SummarySpec} | LinkCapacityValidation.{report,summary}_semantics |
| station_calendar_report / provider / precedence_summary | StationCalendar.{ReportSpec,ProviderSpec,PrecedenceSummarySpec} | StationReservationValidation.semantics |
| station_reservation_report / review_summary / hold_summary / hold_import_readiness_summary | StationCalendar.Reservation{Report,ReviewSummary,HoldSummary,HoldImportReadinessSummary}Spec | same |

## Schema changes (oracle_expected.md "C5c2")
`model_limits` const on three reports (DEC-C5c2-1), `source` string on three station_reservation summaries (DEC-C5c2-2), optional sub-reports in the candidate_refresh embedding (BUG-INT-3); `schema_contract` descriptions kept as before (`schema_contract_field(description: nil)`).

## Verification
- Gate: `tools/gate orbital_planning` PASS (13 steps). `c5c_equivalence_test.exs`: 87 tests, 0 unexpected differences (snapshots recorded from the old validators before deletion). orbital_dynamics tests: communications + artifact_spec + schema + operator_review + cadence_import + validation + candidate_refresh + campaign_planner + constraints + study: 5170/5184 before the last fixes, remaining failures known/unrelated (BUG-C1-1 ValidationEvidence x2, BUG-INT-1 plan_delta, lint freshness, Level5Workflow BUG-M1-1, certificate fixture) plus three not traced to this node: `campaign_plan` `$.assumptions.downlink_rate_mb_s` null, candidate_refresh `freshness_report.accepted_snapshot_age_s` null and `contact_intents[].approval_status` (C5e/contact_intent specs reject null where producers emit it).
- `tools/oracle check`: only `schemas/*.schema.json` differ (30 files, all declared in oracle_expected.md); `contract_closure.py` exits 0.

## Left for C6
- Trim the inner primitive pipelines of the moved `*Contracts` modules and delete the bridges (needs the campaign validators that call them to go through the catalogue).
- Schema-side modules still referenced by other artifacts' providers: `ContactAllocationReportJsonSchema`, `ContactContentionJsonSchema` + `ContactContentionPropertyDispatch` (resource_filter router), `StationReservationReportJsonSchema`, `LinkCapacityReportJsonSchema`, `StationCalendarReportJsonSchema`, `StationReservation{HoldImportReadiness,Review}SummaryJsonSchema`, `StationCalendarSchemaProviders`, `GroundNetworkSchemaProviders`, `LinkCapacityCapabilityContext` (campaign_plan, cadence/operator review row providers).
- Duplicated fragments among the station_calendar specs (`AffectedContacts`, `ProviderCalendarContentionGroups`, `SourceStationCalendarEntries`), and the generated `link_capacity/report_spec/downlink_link_budgets.ex` copy of the downlink budget spec (should become `contract("downlink_link_budget.v1")`).
- `StationReservationValidation` / `PriorityOverrideContracts` keep their `OrbitalDynamics.Contracts.*` names; `layers.exs` namespace-cycle opt-out still needed (DEC-C5c-4).
