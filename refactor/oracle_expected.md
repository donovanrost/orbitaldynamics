# Expected oracle changes

Every intentional change to artifact/report content, by node. tools/oracle diff treats diffs explained here as expected.

## S3: BUG-PRE-1 fix (prior-plan quality-gate summary collection)
- Artifacts affected: none in the S1 corpus (oracle check shows no content diff attributable to the fix).
- Change: `prior_plan_quality_gate_summary_reports/1` now collects embedded summary reports under the `prior_plan` prefix; previously effectively never collected. Plans with a prior plan that embeds operational quality-gate summaries may now produce additional pressure sources.
- Note: `tools/oracle check` in a worktree always differs from baseline on environment-only fields (`*.path` absolute worktree paths, `git_revision`); these are not behaviour changes.
## A2: JSON null decoded as :null is encoded as null, not the string "null"
- Artifacts affected: study_results/ground_track_crossings.json (`$.run.errors.0.error.1.results.0.scan_samples.*.rate`)
- Change: `Artifact.Encoding.stringify_keys/1` maps `:null` to `nil` (JSON null); the private copies turned it into the string "null". See DEC-A2-2.
## E1: candidate-refresh execution policy names SurfaceSite
- Artifacts affected: candidate-refresh execution policy documents (`module_allowlist`, `executable_beam_digests` keys) when generated; not present in the oracle corpus (oracle shows no diff).
- Change: entry `"OrbitalDynamics.GroundStation"` becomes `"OrbitalDynamics.SurfaceSite"` (A1 later replaces module names with declared ids). BEAM digests change with any code edit.
## B2: attitude/path validation bundle hash
- Artifacts affected: `AttitudePathCheck` reports (`source_manifest_sha256`, `verified_file_sha256["export_phases.exs"]`); not in the oracle corpus (oracle shows no diff).
- Change: `priv/validation/attitude_path_orekit/export_phases.exs` aliases `MissionAnalysis.Motion` instead of `Attitude.Motion`, so its pinned SHA256 and the manifest digest changed.
## B3a: mission-analysis baseline bundle hash
- Artifacts affected: `BaselineCheck` reports (`source_manifest_sha256`, `verified_file_sha256["export_inputs.exs"]`); not in the oracle corpus (oracle shows no diff).
- Change: `priv/validation/mission_analysis_orekit/export_inputs.exs` reads `priv/studies/reference_illumination.json` (the studies moved to priv), so its pinned SHA256 and the manifest digest changed.

## A1: declared identifiers replace module names in artifacts and fingerprints
- Artifacts affected: `study_results/*` (planner/propagator/backend/provider fields, `source`/`validator`/`producer` provenance), `validation/*` (`assumptions.validator`), `schemas/*` where enums name them, `mission/*` (resource/path-check/scheduling-strategy/attitude-model `module` values and `pointing_configurations` keys, `generation_provider`), and every content hash derived from them (`mission_plan_snapshot:*`, `mission_execution_checkpoint:*`, plan/checkpoint fingerprints, payload byte counts). Candidate-refresh execution policy documents (`module_allowlist`, `executable_beam_digests` keys, `propagation.module`, `*_provider.module`, `access/eclipse.module`) change the same way (not in the oracle corpus).
- Change: module-name strings and `Elixir.`-prefixed atoms become lower_snake dotted identifiers. Full old -> new table (module names are written without the `OrbitalDynamics.` prefix; `Elixir.OrbitalDynamics.X` maps like `OrbitalDynamics.X`):
  - Planners: `CampaignPlanner.V1/V2/V3` -> `campaign_planner.v1/v2/v3`; `CandidateRefresh.V1` -> `candidate_refresh.v1`; `OperationalReadiness.V1` -> `operational_readiness.v1`.
  - Propagators (`c:Propagator.id/0`): `Propagators.TwoBody` -> `two_body`, `TwoBodyDrag` -> `two_body_drag`, `TwoBodyNx` -> `two_body_nx`, `TwoBodyNxCompiled` -> `two_body_nx_compiled`, `TwoBodyExlaCpu` -> `two_body_exla_cpu`, `J2` -> `j2`, `J2Drag` -> `j2_drag`, `J2ExlaCpu` -> `j2_exla_cpu`.
  - Environment providers (`c:Provider.id/0`): `Environment.ConstantEarthRotationProvider` -> `constant_earth_rotation_provider`, `ExponentialAtmosphereProvider` -> `exponential_atmosphere_provider`, `TabularEarthOrientationProvider` -> `tabular_earth_orientation_provider`, `FixedSunProvider` -> `fixed_sun_provider`, `CampaignEnvironmentProvider` -> `campaign_environment_provider`, `FixedEnvironment` -> `fixed_environment`, `CachedEnvironment` -> `cached_environment`.
  - Event detectors (`c:EventDetector.id/0`): `EventDetectors.AccessWindows` -> `access_windows`, `Eclipses` -> `eclipses`, `GroundTrackCrossings` -> `ground_track_crossings`, `TargetVisibility` -> `target_visibility`, `Nodes` -> `nodes`, `Apsides` -> `apsides`. Events catalog `module` values: `nodes apsides thresholds geometry extrema occultations`.
  - Mission analysis plugins: `Resource.Battery` -> `mission_analysis.resource.battery`, `ReactionWheels` -> `...resource.reaction_wheels`, `Thermal` -> `...resource.thermal`, `Resource.Generation.Declared/SolarArray` -> `mission_analysis.resource_generation.declared/solar_array`, `Path.Checks.Angular/ReflectedBeam` -> `mission_analysis.path_check.angular/reflected_beam`, `Models.FixedAttitude/Illumination/Imaging` -> `mission_analysis.model.fixed_attitude/illumination/imaging`, `Scheduling.Greedy/Reassignment/Replacement` -> `mission_analysis.scheduling.greedy/reassignment/replacement`.
  - Process names: `ScenarioSupervisor` -> `scenario_supervisor`.
  - Execution-policy allowlist and surfaces: `Events.Products` -> `events.products`, `EventSearch[.Source|.Function|.Context]` -> `event_search[.source|.function|.context]`, `Arguments` -> `arguments`, `Artifact.JsonSafety` -> `artifact.json_safety`, `Environment` -> `environment`, `Environment.Provider` -> `environment.provider`, `ForceModels.AtmosphericDrag` -> `atmospheric_drag`, `AccessGeometry` -> `access_geometry`, `EventTiming` -> `event_timing`, `Vector3` -> `vector3`, `Epoch` -> `epoch`, `Frame` -> `frame`, `CentralBody` -> `central_body`, `SurfaceSite` -> `surface_site`, `Scenario` -> `scenario`, `Spacecraft` -> `spacecraft`, `StateVector` -> `state_vector`. The `"Elixir." <> expected` alias acceptance in the serialized-policy identity check is removed.
  - Function references recorded as provenance (arity dropped): `Schema.validate_artifact` -> `schema.validate_artifact`; `Policy.bundle!` -> `policy.bundle`; `CadenceImport.from_*` -> `cadence_import.from_*`; `OrbitData.import_simple_json|import_ccsds_oem|import_ccsds_opm|inspect_tle|inspect_ccsds_omm|import_orbit_data_from_file` -> `orbit_data.<fn>`; `CampaignPlanner.request_validation_report/3` -> `campaign_planner.request_validation_report`; `Study.Manifest` -> `study_manifest`; `Study.Manifest.from_map/1 + StudyRunner.validate_run_inputs/2` -> `study_manifest.from_map + study_runner.validate_run_inputs`; `AuthorityContext.new!/1` -> `authority_context.new`; `CandidateRefresh.run/2` -> `candidate_refresh.run`; `campaign_plan_with_local_search/2`, `certified_local_search/4`, `downlink_link_budget/2`, `resource_state_trace/3` -> arity dropped; `Communications.DownlinkLinkBudget.build/2` -> `downlink_link_budget.build`; `ResourceStateTrace.trace/3` -> `resource_state_trace.trace`; `Timeline.transition_application_report/3` -> `timeline.transition_application_report`; `Environment.model_capabilities/0|provider_capabilities/0` -> `environment.model_capabilities|provider_capabilities`; `Environment.TabularEarthOrientationProvider.fetch_from_file/4` -> `tabular_earth_orientation_provider.fetch_from_file`; `Validation.ExternalTruth.OrekitLeoCase|OrekitJ2DragEnvelope` -> `external_truth.orekit_leo_case|orekit_j2_drag_envelope`.
  - Mission-analysis `strategy` and `pointing_configurations` keys use the same ids; `implementation_tiers` keys and `backend_modules` use propagator ids.
- Note: derived hashes change because the hashed content changed; no hashed logic changed. `tools/oracle check` shows only these identifier substitutions plus the dependent hashes/byte counts (and the A2 `:null` entry above).
## E3: environment data file moves to orbital_astro
- Artifacts affected: `mission/*` reports that record `assumptions.geometry.environment.content_verification.path` (10 files: run_reference_*, run_repeated_service, run_small_constellation, attitude/resolution reports).
- Change: the absolute path of the checked-in campaign environment table is now `.../packages/orbital_astro/data/environment/...` instead of `.../packages/orbital_core/data/environment/...`. Path only; the table content and its sha256 are unchanged. No other oracle diff.

## C2: schemas of the converted pilots
- Artifacts affected: schemas/accepted_planning_state.v1, spacecraft_state_estimate.v1, maneuver_execution_delta.v1, campaign_plan.v1 (+ schema bundle, study_manifest schema, study_results/manifest_field_reference.json which embeds the accepted-state row schema)
- Change: see DEC-C2-3 (richer nested definitions for the three accepted-state contracts; `timeline_activity_precondition_summaries` typed array in campaign_plan.v1).
## E5: none (note on corpus drift)
- E5 changes no artifact. `tools/oracle check` differs from the integration corpus only in C2's schema changes (accepted_planning_state, campaign_plan, maneuver_execution_delta, spacecraft_state_estimate, schema bundle, study_manifest schema, manifest_field_reference), because the corpus was regenerated after C2 merged and the E5 branch does not contain C2.

## R1: mix task names in artifact metadata
- Artifacts affected: oracle corpus `schemas/study_manifest.schema.json` (`$.x-orbital-dynamics.lint_task`) and `study_results/manifest_field_reference.json` (`$.lint_command`); the checked-in copies (`schemas/study_manifest.v1.schema.json`, `study_results/{manifest_field_reference,study_manifest_lint_v1,validation_reference_fixtures}.json`) were edited the same way.
- Change: `lint_command` / `lint_task` now `"mix orbital.study.lint --manifest PATH"` instead of `"mix orbital_dynamics.manifest.lint --manifest PATH"` (task renamed, DEC-R1-1). Hashes derived from these files (if any) follow. Nothing else changes.

## C5c: spec-derived schemas of the contact / station / command-window / link / relay / provider artifacts
- Artifacts affected: `schemas/<name>.schema.json` of the C5c batch (see refactor/nodes/C5c.md), the schema bundle, and the `$defs` of parents that embed them (campaign_plan, campaign_repair, candidate_refresh, contact_allocation_report, ...).
- Change: `model_limits` (and `assumptions` fields compared with the producer) now export `"const"` next to the item enum (DEC-C5c-1). No other schema change; no runtime artifact output changes.
- Also: `provider_counteroffer_{report,review_summary,import_readiness_summary,plan_impact_summary}` `source` is `"type": "string"` instead of `"object"` (DEC-C5c-3).
- Also: `proposed_contact.v1` declares `type` const `"downlink"`, `direction` enum gains `health_check`, and optional `station_reservation_id`, `station_contention_status`, `station_reserved_by`, `station_reservation_status` properties: the old validator already enforced/accepted these, the old schema did not show them.
- Also: `contact_intent.v1` types `station_availability` and `schedule_conflict_status` as `"string"` (they were `"object"` through `FieldTypeHints`; every artifact holds a string); `contact_intent_summary.v1` exports the producer-declared capacity value paths and source values as `const` (unchanged values).
- Also: `relay_data_path_summary.v1` gains `description` on `schema_contract` and `schema_version` (emitted by the spec helpers `schema_contract_field/0`, `schema_version_field/0`); `contact_intent.v1` `timeline_integrity_issues[].issue_type` is optional (the producer emits `type`; the old validator never enforced the schema `required`; BUG-C5c-1).
## C5a: schemas of the converted core / assurance / astro / studies artifacts
- Artifacts affected: `schemas/{backend_acceptance_policy,capability_catalog,local_search_optimization_certificate,manifest_field_reference,model_acceptance_report,monte_carlo_reproducibility_report,pareto_frontier_report,ranking_comparison_report,result_artifact,schema_validation_batch_report,schema_validation_report,study_benchmark,study_manifest_lint,validation_record,validation_reference_fixture_report,validation_reference_report,validation_safety_case_summary}.v1.schema.json`, the parents that embed them (`campaign_repair.v2`, `campaign_strategy.v3`), the schema bundle (also `schema_count` 128 -> 129), and the new `schemas/study_checkpoint.v1.schema.json`. `study_results/*` and `validation/*` artifacts that carry the contract count follow (`capability_catalog_v1.json`, `schema_migration_report_v1.json`, `validation_reference_fixtures.json`).
- Change: see DEC-C5a-2 (corrected types, richer nested definitions), DEC-C5a-3 (`const` model/known limits), DEC-C5a-5 (new contract: contract counts +1).
## BF-1: pin and fixture regeneration
- Artifacts affected: none in the oracle corpus expected beyond what is listed here. Checked-in files regenerated: `schemas/study_manifest.v1.schema.json` (now equal to the exporter output, which already included C2's accepted-state definitions, so the corpus copy does not change), `study_results/validation_reference_fixtures.json` (`reports[45]` `policy_fingerprint` and `refresh_id` only; they hash the external-truth manifest pins updated for A1's identifier substitution).
- Code pins: external-truth manifest sha256/byte counts (`orekit_leo_case`, `orekit_j2_drag_envelope`, `Orbital.Events.EventTiming` access-contract authority identity). If the oracle shows a diff in `validation/*` or event-timing evidence that embeds the leo manifest sha256 (`e9b25436...`, previously `f4dbcf59...`), it is this change.
- `ManeuverReview` reports and `ResourceSummary` input handling: behaviour restored to pre-A2 (null pass-through; atom trust_boundary rejected); no content change for valid input.
## D1: none expected
- D1 moves the link_capacity and contact_allocation lineage stages onto `orbital_lineage` without changing artifact content; `tools/oracle check` is expected to show no diff against the integration corpus beyond git_revision / path noise. (See refactor/nodes/D1.md for the run.)
## C5d: schemas of the resource family
- Artifacts affected: schemas/resource_filter_report.v1, resource_filter_summary.v1, resource_projection_report.v1, resource_projection_flow_summary.v1 (+ parents' `$defs`: campaign_plan.v1, campaign_repair.v2, candidate_refresh.v1, schema bundle and any study-manifest/field-reference copies).
- Change: see DEC-C5d-1 (`invalid_resource_summary_inputs` / `invalid_activity_inputs` are arrays of objects; redundant `additionalProperties: true` dropped on list items). No runtime artifact content changes.
## D2e: none
- D2e unifies operational-feedback normalization; `tools/oracle check` is identical to the integration corpus (395 files; `study_mission_plan_checkout` errors as before). See refactor/nodes/D2e.md.
## C5b: schemas of the converted planning artifacts
- Artifacts affected: schemas/{activity_template,authority_context,maneuver_review_report,policy_decision,timeline_*}.v1 for the 24 C5b artifacts, parents embedding them in `$defs` (cadence_import_manifest, campaign_plan, campaign_repair.v2, campaign_strategy.v3, operator_review_package, result_artifact, strategy_recommendation), and the schema bundle.
- Change: `description` added to every `schema_contract` property; type fixes and relaxed nested `required` lists per DEC-C5b-2. Validator behaviour is unchanged (equivalence tests).

## C5e: candidate-refresh / candidate / realized-feedback specs
- Artifacts affected: `schemas/candidate_refresh.v1`, `schemas/freshness_report.v1`, `schemas/invalidated_candidate.v1`, `schemas/campaign_repair.v2` (its `$defs/freshness_report.v1`), the schema bundle. No runtime or study output changes.
- Change (DEC-C5e-1): `freshness_report.v1` `accepted_state_quality_level` and `state_quality_status` are typed `string` (were `object`, a FieldTypeHints default; the artifact holds strings); `invalidated_candidate.v1` `invalidated_reason` typed `string` (was `object`). In `candidate_refresh.v1`: `$defs/candidate_activity.v1` now equals the standalone `candidate_activity.v1` schema (was a reduced legacy build), the embedded freshness fields above are strings, and `resource_filter_report.invalid_resource_summary_inputs` is an array (was `object`).

## D2a: none expected
- D2a moves collection of every remaining family onto `orbital_lineage` declarations; content is unchanged (`tools/oracle check` identical to the integration corpus).

## D2b: none expected
- D2b moves the summary stage of the candidate refresh source reports onto `orbital_lineage` declarations; content is unchanged (`tools/oracle check` identical to the integration corpus).

## C5f: exported schema corrections for the campaign artifacts (DEC-C5f-3)
- Artifacts affected: `schemas/branch_comparison_report.v1`, `campaign_plan_search_trace.v1`, `campaign_repair.v2`, `campaign_request_lint.v1`, `campaign_strategy.v3`, `objective_satisfaction_report.v1`, `objective_tradeoff_report.v1`, `score_term_report.v1`, `strategy_branch.v1`, `quality_gate_report.v1`, `plan_delta.v1`, `planned_activity.v1`, `timeline_activity_state.v1`, `campaign_plan.v1` and `candidate_rejection_report.v1` (their `$defs`), the schema bundle.
- Change: schema-side only (see DEC-C5f-3): removed the wrong `planned_activity.v1` constant on `cadence_import.schema_contract`, string types for `source`/`label`/`derived_source`, free `risk_indicators[].value`/`trust_boundaries`, number `required_observations`, relaxed `source_candidate_activities` required list, `model_limits` constants, `planner`/`semantic_validator` constants, `approval_status` enum, `schema_contract` descriptions. Embedded reports in repair/strategy are `contract()` fields (their schema is `{"type":"object"}` plus `$defs`). No runtime or study output changes.
## C5c2: schemas of the contact_allocation / contact_contention / link_capacity / station_calendar / station_reservation artifacts
- Artifacts affected: `schemas/<name>.schema.json` of the 17 artifacts of node C5c2 that differ, the bundle, and the `$defs` of parents that embed them (campaign_plan, campaign_repair, candidate_refresh, contact_allocation_report, provider_counteroffer_report, ...).
- Change: `model_limits` of `contact_contention_report`, `contact_contention_resolution_report` and `station_calendar_report` now export `"const"` (the old validators already enforced equality; DEC-C5c2-1). `station_reservation_{review_summary,hold_summary,hold_import_readiness_summary}.source` is `"type": "string"` instead of `"object"` (the artifacts hold a string; DEC-C5c2-2). `candidate_refresh.v1` `contact_allocation_report.{station_calendar_report,contact_filter_report,contact_contention_report,contact_contention_resolution_report}` are no longer `required` when embedded (BUG-INT-3). Otherwise byte-level key-order differences only. No runtime artifact output changes.
- Also: `contact_contention_resolution_report.v1` and `contact_allocation_report.v1` `recommendations[].selected_contact_id` (source_contention_recommendation) is no longer `required` (ambiguous-identity recommendations omit it; the old validator never required it; DEC-C5c2-6).
## C5g: operator review / Cadence import / readiness / quality gate / execution / strategy recommendation / timeline feedback specs
- Artifacts affected: `schemas/{execution_report,operational_execution_boundary_summary,operational_import_eligibility_summary,operational_quality_gate_*_summary (5),operational_readiness_gate_summary,operational_readiness_report,timeline_feedback_report}.v1`, the parents that embed them in `$defs` (campaign_plan, campaign_repair.v2, quality_gate_report, result_artifact, timeline_activity_state, validation_safety_case_summary), the schema bundle, `schemas/study_manifest.v1.schema.json` (embeds the feedback report) and `study_results/manifest_field_reference.json`. No runtime or study output changes. (`study_mission_plan_checkout` errors in the integration corpus too.)
- Change (DEC-C5g-1): `schema_contract` description on the 13 generated schemas; `operational_readiness_report.assumptions` is an array of strings; `execution_report.status` enum; feedback trust boundary nesting. Validator behaviour is unchanged (equivalence tests).

## D2c: none expected
- D2c moves the provenance projections (the `*_replay_summary` artifacts and the `source_report_*` fields of the source report summary) onto `orbital_lineage` declarations; content is unchanged (`tools/oracle check` shows no difference outside what other merges changed in `schemas/`).

## D2d: none
- The risk stage migration is behaviour-preserving: `tools/oracle check` is identical to the integration corpus.

## BF-2: spec nullability / fragment corrections and the link capacity summary id lists
- Artifacts affected: `schemas/{cadence_import_manifest,campaign_plan,campaign_repair.v2,campaign_strategy.v3,candidate_refresh,contact_allocation_*,contact_intent,contact_contention_resolution_summary,freshness_report,operational_*,operator_review_package,quality_gate_report,station_calendar_*,strategy_recommendation,timeline_activity_precondition_summary,...}` (field `type` gains `"null"` for the 25 declarations of DEC-BF2-1; `contact_intents[].approval_status` loses its three-value enum; `contact_intent` `timeline_integrity_issues[]` declares `type` instead of `issue_type`), the schema bundle and `schemas/study_manifest.v1.schema.json`.
- `study_results/validation_reference_fixtures.json` (211 fixtures, contract counts 129, the study_checkpoint fixture) and `study_results/schema_validation_batch_report_v1.json` (156 files): checked-in artifacts brought up to date with C5a.
- `link_capacity_summary.v1` gains `contact_ids: []` / `selected_contact_ids: []` where it used to omit them (DEC-BF2-3).
- Risk kinds: integer-zero counts no longer count as pressure (BUG-D2d-1), see the node report for the oracle diff.

## C7: candidate-refresh policy fingerprint and refresh id
- Artifacts affected: `study_results/validation_reference_fixtures.json` (fixture `candidate_refresh_execution.v1`: `policy_fingerprint`, `refresh_id`), plus any study result that embeds the candidate-refresh execution policy fingerprint.
- Change: the executable-module hash of `Orbital.Events.EventTiming` changed because its Orekit access contract moved to `Orbital.Evidence.AccessTimingContract`. Values updated in the fixture and the checked-in report; all other 211-fixture report content is byte-identical.

## C5g (retroactive, found at M2): error paths of the embedded execution report
- Artifacts affected: `validation/generated/ground_track_crossings.json` (`errors[].path`, `remediation[].path`).
- Change: the failing paths read `$.execution_report.node_distribution` and `$.execution_report.scenario_count` instead of `$.node_distribution` / `$.scenario_count`. Same two errors, same messages (BUG-M2-3).

## M2: nothing new
- M2 changes no artifact. See refactor/milestones/M2.md for the reconciliation.
