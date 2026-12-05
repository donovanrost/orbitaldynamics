# C5d Spec migration: resource / subsystem-model artifacts
Status: DONE (7 of 7 converted; 6 bridged to the legacy validators, 1 fully converted).

## What changed
- Seven artifacts declared once as `Orbital.Artifact.Spec` modules in orbital_planning; registered in `OrbitalDynamics.Planning.ArtifactCatalog`; removed from `Contracts.CentralCatalog` (registry modules deleted).
- 45 validator-closure files (`refactor/scripts/C5d/closure.py`) `git mv`ed unchanged from orbital_dynamics/contracts to the same relative path in orbital_planning (module names unchanged); `orbital_dynamics/contracts` added to planning's `ops_planning` layer; planning `.formatter.exs` imports `orbital_artifact`.
- Snapshot of the old validators recorded before registration (`refactor/scripts/C5d/record_snapshot.exs`; C2's script fixed for module-name prefixes and the renamed Equivalence module). Resource traces: study_results holds none, `extract_trace_fixture.exs` builds five from the producer.
- Equivalence test and fixtures moved to orbital_planning (`test/orbital_dynamics/resource_contracts_equivalence_test.exs`, `test/fixtures/{equivalence,study_results}`).

| artifact | spec module (orbital_planning/lib/orbital_dynamics/...) | bridged? | old modules deleted | equivalence |
|---|---|---|---|---|
| resource_filter_report.v1 | resource_filter/report_spec/report_spec.ex (+ fragments) | yes, `ResourceValidation.validate_resource_filter_report` | `ResourceFilterRegistryContracts` | 0 unexpected (593 corpus) |
| resource_filter_summary.v1 | resource_filter/summary_spec/summary_spec.ex (shares report fragments) | yes, `ResourceValidation.validate_resource_filter_summary` | same registry; `schema/resource_filter_summary_json_schema.ex`, `PlanningAnalysisPropertyDispatch.resource_filter_summary` | 0 unexpected (174) |
| resource_projection_report.v1 | resource_projection/report_spec/report_spec.ex (+ fragments) | yes | `ResourceProjectionRegistryContracts`, `schema/resource_projection_property_dispatch.ex` | 0 unexpected (1375) |
| resource_projection_flow_summary.v1 | resource_projection/flow_summary_spec/flow_summary_spec.ex | yes | same registry | 0 unexpected (685) |
| resource_summary.v1 | resource_summary/report_spec/report_spec.ex | yes, `ResourceSummaryContracts.validate` | `ResourceSummaryRegistryContracts`, `ResultArtifactPropertyDispatch.resource_summary` + router clause | 0 unexpected (235) |
| resource_state_trace.v1 | resource_state_trace/trace_spec/trace_spec.ex | yes, `ContractChecks.validate` (959 lines) | `ResourceStateTrace.Contract`, `schema/resource_state_trace_json_schema.ex` | 0 unexpected (884) |
| subsystem_model_capability.v1 | subsystem_model/capability_spec/capability_spec.ex | no (drift check is `SubsystemModel.known_limits_drift?/1`) | registry entry, `ModelCapabilityValidation` clause, `ModelCapabilityContracts.validate_subsystem_model`, `JsonDocument` allOf branch | 0 unexpected (79) |

Differences seen (all informational or mutation-only `new_stricter`): see DEC-C5d-1/2.

## Gate / tests / oracle
- `tools/gate orbital_planning` (planning, studies, dynamics, workspace): PASS, 13 steps. The ops_planning layer needs `namespace_cycles: false` (BUG-C5d-1).
- orbital_planning: `mix test` 30/30 (16 are the moved equivalence tests).
- orbital_dynamics `test/orbital_dynamics/schema test/orbital_dynamics/artifact_spec`: 1211/1213 on the first run; failures BUG-C1-1 (known) and a `must be a binary` expectation, fixed (`$.source` now `must be a string`). Targeted resource/capability/schema-export/mix tests: failures are BUG-M1-1 (Level5Workflow), BUG-C5d-2 (ResourceSummaryTest, untouched producer) after the fixes below.
- `tools/oracle check`: 8 schema files differ, all declared (`oracle_expected.md` C5d: filter report/summary, projection report/flow summary, campaign_plan, campaign_repair, candidate_refresh, bundle). No runtime output change.
- `python3 -I refactor/scripts/C4/contract_closure.py`: passes.

## Out-of-scope edits
- `campaign_planner/hard_feasibility.ex` validates the trace through `ResourceStateTrace.TraceSpec`.
- 45 moved helper files (identical moves expected from other batches; policy/approval/authority family is C5b's).
- `SubsystemModel.validation_levels/0`, `known_limits_drift?/1` public.

## Shared pieces left for C6
- `Contracts.ResourceValidation` (campaign validators still call `validate_optional_*`), `ResourceFilterCapabilityContext`, `ResourceFilterReportJsonSchema`, `FilterReportPropertyDispatch` (resource branch dead, contact branch live), `FilterResourcePropertyRouter` (contact filter and contention only now).
- `schema/resource_{summary,projection_report,projection_flow_summary,projection_handoff}_json_schema.ex`: still used by `ResourcePlanningSchemaProviders` (row schemas for candidate refresh etc.) and quality-gate unavailable_resource_summary.
- `CapabilityJsonSchema` / `ModelCapabilityPropertyDispatch` subsystem branches (file shared with environment capabilities, C5a); `FieldTypeHints` untouched (`invalid_*_inputs` hint is wrong and global).
- `approval_policy_registry_contracts.ex` + `PolicyValidation` closure now in planning but still registered through `CentralCatalog` (C5b converts).
- Spec `schema_keywords` for subsystem_model_capability is a static copy of the per-id known limits (pinned by a test).
- Vocabularies in the generated specs are still literal lists (model limits, suppression reasons, statuses); referencing the producers' `capabilities/0` is a follow-up.

## Bugs / decisions
DEC-C5d-1, DEC-C5d-2; oracle_expected entry for the resource schemas.
