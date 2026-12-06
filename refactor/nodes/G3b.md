# G3b Carve orbital_campaign and orbital_replanning
Status: DONE
## What changed
- New packages `orbital_campaign` (deps campaign_evidence, optimization, review, studies per G1 report section 7) and `orbital_replanning` (deps campaign); packages.exs rows updated, root README list, orbital_dynamics depends on both. Both compile without orbital_dynamics. `.formatter.exs` import orbital_artifact; layers.exs one layer each with `namespace_cycles: false` (same carry-over as evidence/review; see follow-ups). orbital_dynamics layers.exs drops its `campaign` layer.
- Moved with `git mv` (`refactor/scripts/G3b/move.py`, replayable): campaign 253 lib files (~45.8K lines incl. 165 contracts) + 2 `.schema.json` companions, 37 tests; replanning 240 lib files (~47.0K lines incl. 187 contracts), 3 tests. Module names and paths unchanged (R3).
- U1 (DEC-G3b-1): new `OrbitalDynamics.Replanning` (V2/V3 entry points + request validation report); `CampaignPlanner` facade keeps V1; `StrategyOrchestration` no longer calls the facade (`RepairOrchestration.repair/1`). Callers retargeted (`retarget_callers.py`).
- Catalogues (DEC-G3b-2): `Campaign.ArtifactCatalog` (32), `Replanning.ArtifactCatalog` (7); `CandidateRefresh.ManifestSection` registration moved to orbital_campaign. CentralCatalog keeps the four aggregators. Schemas regenerated: no diff.
- DEC-G3b-3: shared `source_reports.schema.json` moved to orbital_campaign `priv/schemas`, read via `Application.app_dir/2`.
- `refactor/renames/orbital_campaign.exs` (313 entries) and `orbital_replanning.exs` (~250, incl. `OrbitalDynamics.Replanning` => `Orbital.Replanning` and the catalogues). Not applied.
## Gate
`tools/gate orbital_artifact` (includes every package above it, orbital_dynamics and packages check): see result below.
## Targeted tests
- orbital_campaign: 180 passed. orbital_replanning: 5 passed.
- orbital_dynamics subset (18 files: file_backed_facade, repair_determinism, repair_shifted_access, strategy baseline/branch/eligibility/urgent/approval/capacity-pack/pressure-events, repair_artifact_input_validation, campaign_planner_test, v1 local search, schema repair/strategy contracts and handoff tests, schema_validation replay): 90 passed.
## Oracle
`tools/oracle check`: identical to integration (397 files); existing `study_mission_plan_checkout` error unchanged.
## Out-of-scope edits
- One-line app_dir edit in `contracts/campaign_repair_spec/campaign_repair_spec.ex` (stays in orbital_dynamics; DEC-G3b-3). It overlaps with C6u2's area: if it conflicts, re-run `priv_schema.py`.
## Bugs logged
None.
## Decisions logged
DEC-G3b-1 .. DEC-G3b-4.
## Follow-ups / notes for downstream nodes
- Replay: `move.py` (after `mix orbital.new_package` and deleting the placeholder `lib/orbital/*.ex`), `priv_schema.py`, `catalogs.py` (needs the rename maps), `retarget_callers.py`; then `mix format` in campaign, replanning, dynamics.
- 12 support-bound tests remain in orbital_dynamics (10 `campaign_planner/{repair_artifact_input_validation, repair_station_calendar_provider_source, strategy_approval_policy, strategy_branch_derivation, strategy_capacity_pack_source_report, strategy_provider_reservation_request_source_report, strategy_recommendation_pressure_events, strategy_reservation_conflict_source_report, strategy_resource_projection_flow_summary, strategy_station_pressure_source_report}_test`, `schema/{campaign_repair_handoff_validation, strategy_recommendation_risk_context_coverage}_test`); G4b3 moves them with `TestSupport`/`support.exs` (which then need a shared test-support package or per-package copies). All other facade-bound tests: G4b3.
- Contracts placed above their artifact's owner (28, from G1_split_tables.txt; push down once upward calls are removed): to dynamics: campaign_artifact_validation, campaign_plan_spec/campaign_plan_spec (owner campaign); campaign_repair_spec, campaign_strategy_spec, strategy_recommendation_spec (owner replanning). Review validators now in campaign: operational_execution_boundary_summary_spec, operational_import_eligibility_summary_spec, operational_quality_gate_{import_readiness,operator_training,schema_validation,unavailable_resource}_summary_spec, operational_quality_gate_summary_spec, operational_readiness_checks, operational_readiness_gate_summary_spec, operational_readiness_report_spec, quality_gate_report_spec, timeline_feedback_report_contracts. Review validators now in replanning: operator_review_package_spec, operator_review_row_callbacks, operator_review_validation, scheduler_handoff_manifest_spec, scheduler_handoff_row_handoff_callbacks, scheduler_handoff_source_review_row_callbacks, scheduler_handoff_validation, timeline_feedback_report_checks, timeline_feedback_report_spec. Evidence validators now in campaign: operational_feedback_contracts, source_evidence_validation. Consequence: `Orbital.Review`-owned specs (e.g. `OperatorReview.PackageSpec`) are catalogued by orbital_replanning.
- C6u2 unbridges `CampaignArtifactValidation`; after it merges the aggregators in CentralCatalog may move into their packages.
- campaign and replanning keep `namespace_cycles: false`; drop after R3 (same as evidence/review).
- orbital_dynamics mix.exs still lists orbital_campaign_evidence, orbital_review as direct deps (transitive anyway); G4a may prune.
