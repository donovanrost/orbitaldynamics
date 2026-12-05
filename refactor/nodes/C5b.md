# C5b Spec migration: timeline / policy / approval / authority / activity / maneuver-review artifacts
Status: DONE (24 of 24 converted, all bridged).
Specs live under `packages/orbital_planning/lib/orbital_dynamics/` and are registered in `OrbitalDynamics.Planning.ArtifactCatalog`. Scripts: `refactor/scripts/C5b/` (`build_specs.sh` regenerates every spec: generate, dedupe, vocab, bridges, hand edits).

| artifact | spec module (dir under orbital_planning/lib/orbital_dynamics) | bridged? | old modules deleted | equivalence |
|---|---|---|---|---|
| activity_template.v1 | `OrbitalDynamics.ActivityTemplateCatalog.TemplateSpec` (`activity_template_catalog/template_spec/template_spec.ex`) | yes | registry entry + clause, `ActivityTemplateCatalog.Contract` | 0 unexpected |
| approval_requirement.v1 | `OrbitalDynamics.Policy.ApprovalRequirementSpec` (`policy/approval_requirement_spec/`) | yes | registry entry + clause | 0 unexpected |
| authority_context.v1 | `OrbitalDynamics.AuthorityContext.ContextSpec` (`authority_context/context_spec/`) | yes | registry entry + clause | 0 unexpected |
| maneuver_recommendation.v1 | `OrbitalDynamics.ManeuverReview.RecommendationSpec` (`maneuver_review/recommendation_spec/`) | yes | registry entry + clause | 0 unexpected |
| maneuver_review_report.v1 | `OrbitalDynamics.ManeuverReview.ReportSpec` (`maneuver_review/report_spec/`) | yes | registry entry + clause | 0 unexpected |
| operational_timeline_report.v1 | `OrbitalDynamics.Timeline.OperationalTimelineReportSpec` (`timeline/operational_timeline_report_spec/`) | yes | registry entry + clause | 0 unexpected |
| planned_activity.v1 | `OrbitalDynamics.Activity.PlannedActivitySpec` (`activity/planned_activity_spec/`) | yes | registry entry + clause | 0 unexpected |
| policy_decision.v1 | `OrbitalDynamics.Policy.PolicyDecisionSpec` (`policy/policy_decision_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_activity_approval_state.v1 | `OrbitalDynamics.Timeline.ActivityApprovalStateSpec` (`timeline/activity_approval_state_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_activity_lifecycle_state.v1 | `OrbitalDynamics.Timeline.ActivityLifecycleStateSpec` (`timeline/activity_lifecycle_state_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_activity_precondition_summary.v1 | `OrbitalDynamics.Timeline.ActivityPreconditionSummarySpec` (`timeline/activity_precondition_summary_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_activity_state.v1 | `OrbitalDynamics.Timeline.ActivityStateSpec` (`timeline/activity_state_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_activity_status_state.v1 | `OrbitalDynamics.Timeline.ActivityStatusStateSpec` (`timeline/activity_status_state_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_dependency_impact_summary.v1 | `OrbitalDynamics.Timeline.DependencyImpactSummarySpec` (`timeline/dependency_impact_summary_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_diff_report.v1 | `OrbitalDynamics.Timeline.DiffReportSpec` (`timeline/diff_report_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_diff_summary.v1 | `OrbitalDynamics.Timeline.DiffSummarySpec` (`timeline/diff_summary_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_integrity_report.v1 | `OrbitalDynamics.Timeline.IntegrityReportSpec` (`timeline/integrity_report_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_lifecycle_state_summary.v1 | `OrbitalDynamics.Timeline.LifecycleStateSummarySpec` (`timeline/lifecycle_state_summary_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_preservation_report.v1 | `OrbitalDynamics.Timeline.PreservationReportSpec` (`timeline/preservation_report_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_preservation_status.v1 | `OrbitalDynamics.Timeline.PreservationStatusSpec` (`timeline/preservation_status_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_publication_summary.v1 | `OrbitalDynamics.Timeline.PublicationSummarySpec` (`timeline/publication_summary_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_revision.v1 | `OrbitalDynamics.Timeline.RevisionSpec` (`timeline/revision_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_transition_application_report.v1 | `OrbitalDynamics.Timeline.TransitionApplicationReportSpec` (`timeline/transition_application_report_spec/`) | yes | registry entry + clause | 0 unexpected |
| timeline_transition_application_summary.v1 | `OrbitalDynamics.Timeline.TransitionApplicationSummarySpec` (`timeline/transition_application_summary_spec/`) | yes | registry entry + clause | 0 unexpected |

## What changed
- 24 specs + 8 shared fragments (`OrbitalDynamics.Planning.ArtifactFragments.*`); vocabularies and model limits reference `Timeline.capabilities/0`, `FeedbackVocabulary` and the capability contexts (59 enums, 36 key lists, 20 limit fields).
- Bridging (all 24): `semantic_checks/2` calls the leaf validator. The 54 leaf-closure files (`contracts/*`, list in `refactor/scripts/C5b/leaf_closure.py`) were `git mv`ed unchanged to orbital_planning. Removed registry entries/clauses: 8 registry modules deleted (operational_timeline, planned_activity, timeline_activity_state, timeline_diff, timeline_integrity, timeline_preservation, timeline_publication, timeline_transition), 3 cut (approval_policy, strategy_maneuver, timeline_feedback_state); `CentralCatalog` lost the 8.
- Edits to moved/shared helpers (registry reads replaced by `Orbital.Artifact.Catalog.fetch/1`): `OperationalTimelineValidation`, `TimelineArtifactValidation`, `PolicyValidation`, `DecisionSupportValidation.require_registered_fields`, `ActivityArtifactValidation`; `PlannedActivityContracts.validate_semantics/3` and `ActivityTemplateCatalog.ContractChecks.validate/4` split out of their old `validate`.
- New spec option `json_boundary: true` (orbital_artifact `Spec`/`Validator`): runs `JsonSafety` before field checks; used by maneuver_review_report (old validator did the same).
- `schema_to_spec.py`: boolean schema `true` handled; `record_snapshot.exs`: alias fixed after R1. planning `layers.exs`: layers `contracts`, `artifact_fragments`, `artifact_specs`, `catalog`; `.formatter.exs` imports orbital_artifact.
- Tests: `orbital_planning/test/orbital_dynamics/artifact_specs/planning_artifact_specs_test.exs` (48 tests: catalogue agreement + equivalence against `test/fixtures/equivalence/*.json`; base artifacts in `test/fixtures/base_artifacts/`). `orbital_dynamics/test/orbital_dynamics/artifact_spec/c5b_schema_test.exs`: schema file equality for all 24. Old dynamics schema tests stay (they still pass through the catalogue); message/path expectations adjusted in 5 files (`must be a binary` -> `must be a string`, `$.model_limits` -> prefix match, `is required`).
- Schemas regenerated: see oracle_expected.md and DEC-C5b-2 (schema_contract description, 5 type/required fixes).

## Left for C6 (shared / not done)
- Schema side kept because dispatchers/providers are shared and `JsonDocument.build` already bypasses them for spec-backed contracts: `json_schema_property_router.ex` and `reference_policy_property_router.ex` clauses for the 24 names, `timeline_report_property_router`, `strategy_planning_property_router`, `execution_artifact_property_router`, `campaign_artifact_property_router`, `activity_schema_providers`, `*_json_schema.ex` (timeline_preservation, timeline_transition_application, timeline_activity_state, timeline_activity_lifecycle_state, approval_requirement, timeline_diff_summary, policy_decision, timeline_dependency_impact_summary) and their dispatch/provider modules; `FieldTypeHints` entries.
- Bridges to split: all 24 leaf validators (the 54 moved files), then delete the wrappers `TimelineArtifactValidation` etc. once campaign validators use `contract(...)`.
- Hand validators still call the wrappers (campaign code); `PolicyValidation.validate_bundle` (policy_bundle.v1) unconverted.
- Weak equivalence coverage: authority_context and timeline_revision have only a malformed base artifact in study_results.
## Bridge pruning (coordinator request, not done)
No lines were removed from the bridged leaf validators (0 of ~6000 per artifact). Reason: the unconverted campaign validators still call the same leaf modules through the wrappers (`TimelineArtifactValidation.validate_optional_*`, `PolicyValidation`, `DecisionSupportValidation`, ...) to validate embedded copies, so deleting the type/required/enum checks there would loosen the campaign artifacts until they are converted (their nested `contract(...)` fields then validate through the specs). Prune after all C5 batches merge (C6): the equivalence fixtures in `orbital_planning/test/fixtures/equivalence` are the safety net.

## Verification
`tools/gate orbital_planning` PASS; `mix test` orbital_planning 62/62; dynamics `test/orbital_dynamics/schema test/orbital_dynamics/artifact_spec`: only BUG-C1-1 fails; oracle: see commit/final report; `contract_closure.py` passes.
