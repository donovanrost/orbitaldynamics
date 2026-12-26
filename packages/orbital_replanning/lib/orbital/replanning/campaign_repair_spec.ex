defmodule Orbital.Replanning.CampaignRepairSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "campaign_repair.v3",
    revision: 2,
    family: "campaign_repair",
    version: 3,
    semantic_checks: :after_own_primitives,
    nested_contracts: [
      "planned_activity.v2",
      "plan_delta.v2",
      "approval_requirement.v2",
      "operational_timeline_report.v2",
      "timeline_transition_application_report.v2",
      "command_window_report.v2",
      "maneuver_review_report.v2",
      "operator_review_package.v2",
      "scheduler_handoff_manifest.v2",
      "operational_readiness_report.v2",
      "operational_import_eligibility_summary.v2",
      "operational_readiness_gate_summary.v2",
      "operational_execution_boundary_summary.v2",
      "operational_quality_gate_summary.v2",
      "operational_quality_gate_unavailable_resource_summary.v2",
      "operational_quality_gate_operator_training_summary.v2",
      "operational_quality_gate_schema_validation_summary.v2",
      "operational_quality_gate_import_readiness_summary.v2",
      "quality_gate_report.v2",
      "contact_intent.v2",
      "contact_intent_summary.v2",
      "realized_state_snapshot.v3",
      "resource_summary.v1",
      "candidate_diff_report.v1",
      "source_window_lineage.v1",
      "freshness_report.v1",
      "refresh_budget_report.v1",
      "station_calendar_provider.v1",
      "station_calendar_report.v2",
      "station_calendar_precedence_summary.v2",
      "station_reservation_report.v2",
      "station_reservation_review_summary.v2",
      "station_reservation_hold_import_readiness_summary.v2",
      "station_reservation_hold_summary.v2",
      "contact_allocation_summary.v2",
      "contact_allocation_station_pressure_summary.v2",
      "contact_allocation_reservation_conflict_summary.v2",
      "contact_allocation_capacity_pack_summary.v2",
      "contact_allocation_provider_reservation_request_summary.v2",
      "contact_filter_report.v2",
      "resource_filter_report.v2",
      "resource_filter_summary.v2",
      "resource_projection_report.v2",
      "resource_projection_flow_summary.v2",
      "timeline_feedback_report.v2",
      "timeline_diff_report.v2",
      "timeline_diff_summary.v1",
      "timeline_integrity_report.v2",
      "timeline_dependency_impact_summary.v2",
      "timeline_lifecycle_state_summary.v1",
      "timeline_activity_precondition_summary.v1",
      "timeline_activity_state.v2",
      "timeline_activity_status_state.v1",
      "timeline_activity_approval_state.v1",
      "timeline_activity_lifecycle_state.v2",
      "timeline_preservation_status.v1",
      "timeline_publication_summary.v2",
      "timeline_preservation_report.v1",
      "timeline_transition_application_summary.v2",
      "schema_validation_report.v1",
      "schema_validation_batch_report.v1",
      "model_acceptance_report.v1",
      "validation_safety_case_summary.v2",
      "provider_counteroffer_report.v2",
      "provider_counteroffer_review_summary.v1",
      "provider_counteroffer_plan_impact_summary.v1",
      "provider_counteroffer_import_readiness_summary.v1",
      "objective_tradeoff_report.v1",
      "constraint_report.v1",
      "objective_satisfaction_report.v1",
      "contact_allocation_report.v2",
      "contact_contention_report.v2",
      "contact_contention_resolution_report.v2",
      "contact_contention_resolution_summary.v2",
      "score_term_report.v1",
      "link_capacity_report.v2",
      "link_capacity_summary.v2",
      "relay_data_path_summary.v1",
      "candidate_rejection_report.v2"
    ]

  # Shared with candidate_refresh.v2 (the verbatim schema is not yet a spec).
  @source_reports_schema_path Application.app_dir(
                                :orbital_campaign,
                                "priv/schemas/candidate_refresh_source_reports.schema.json"
                              )
  @external_resource @source_reports_schema_path
  @source_reports_schema Orbital.Artifact.Patterns.read_schema!(@source_reports_schema_path)

  schema_version_field()
  field :generated_at, :string, required: true
  field :planner, :string, required: true, const: "campaign_planner.v2"
  field :source_plan_id, :stable_id, required: true
  field :current_epoch_s, :number, required: true
  field :remaining_horizon, :map, required: true

  field :activities,
        list_of(nested(Orbital.Replanning.CampaignRepairSpec.Activities)),
        required: true

  field :source_candidate_activities,
        list_of(nested(Orbital.Replanning.CampaignRepairSpec.SourceCandidateActivities)),
        required: true

  field :deltas, list_of(nested(Orbital.Replanning.CampaignRepairSpec.Deltas)), required: true

  field :approval_requirements,
        list_of(nested(Orbital.Replanning.CampaignRepairSpec.ApprovalRequirements)),
        required: true

  field :approval_status,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"]), required: true

  field :approval_policy, nested(Orbital.Campaign.Planner.SpecFragments.ApprovalPolicy),
    required: true

  field :policy_decision, nested(Orbital.Campaign.Planner.SpecFragments.PolicyDecision),
    required: true

  field :warnings, list_of(:string), required: true
  field :realized_state_snapshot, :map, required: true
  field :repair_policy, :map, required: true
  field :scoring_policy, :map, required: true
  field :score, :number, required: true
  field :score_terms, map_of(:number), required: true
  field :assumptions, :map, required: true
  field :provenance, :map, required: true
  field :repair_metadata, :map, required: true
  field :study_id, :stable_id
  field :source_planner, :string
  field :change_summary, :map
  field :preserved_activities, :list
  field :approval_rule_matches, :list
  field :operational_timeline_report, contract("operational_timeline_report.v2")

  field :timeline_transition_application_report,
        nested(Orbital.Replanning.CampaignRepairSpec.TimelineTransitionApplicationReport),
        check:
          {Orbital.Timeline.TransitionApplicationChecks,
           :validate_optional_timeline_transition_application_report}

  field :command_window_report, contract("command_window_report.v2")
  field :operator_review_package, contract("operator_review_package.v2")
  field :scheduler_handoff_manifest, contract("scheduler_handoff_manifest.v2")

  field :source_operational_readiness_report, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_readiness_report}

  field :source_operational_import_eligibility_summary, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_import_eligibility_summary}

  field :source_operational_readiness_gate_summary, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_readiness_gate_summary}

  field :source_operational_execution_boundary_summary, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_execution_boundary_summary}

  field :source_operational_quality_gate_summary, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_quality_gate_summary}

  field :source_operational_quality_gate_unavailable_resource_summary, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_quality_gate_unavailable_resource_summary}

  field :source_operational_quality_gate_operator_training_summary, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_quality_gate_operator_training_summary}

  field :source_operational_quality_gate_schema_validation_summary, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_quality_gate_schema_validation_summary}

  field :source_operational_quality_gate_import_readiness_summary, :map,
    check:
      {Orbital.Campaign.OperationalReadiness.Checks,
       :validate_optional_operational_quality_gate_import_readiness_summary}

  field :source_quality_gate_report, :map,
    check: {Orbital.Campaign.OperationalReadiness.Checks, :validate_optional_quality_gate_report}

  field :source_contact_intents, :list

  field :source_contact_intent_summary, :map,
    check: {Orbital.Campaign.Contracts.ContactIntentValidation, :validate_optional_summary}

  field :source_realized_state_snapshot, :map,
    check: {Orbital.Campaign.Contracts.RealizedStateValidation, :validate_optional_snapshot}

  field :source_resource_summaries, :list

  field :source_suppressed_candidate_activities,
        list_of(nested(Orbital.Replanning.CampaignRepairSpec.SourceCandidateActivities))

  field :source_candidate_diff_report, :map,
    check: {Orbital.Campaign.CandidateRefresh.DiffChecks, :validate_optional_report}

  field :source_candidate_refresh_provenance, :object,
    check:
      {Orbital.Campaign.Contracts.CandidateRefreshReportContracts, :validate_optional_provenance} do
    field :run_input_sources, map_of(list_of(:string))
    field :source_reports, :json_term, schema: @source_reports_schema
  end

  field :source_candidate_refresh_assumptions, :map

  # Exported as the exact list (equal to candidate_refresh.v2 `model_limits`); the stale-list
  # check is the semantic `CandidateRefreshModelLimitContracts` call.
  field :source_candidate_refresh_model_limits, list_of(:string),
    check: {Orbital.Campaign.Contracts.CandidateRefreshModelLimitContracts, :validate},
    schema: %{
      "const" => [
        "requires_precomputed_refreshed_event_results",
        "sampled_window_boundaries",
        "thin_resource_filter",
        "thin_ground_network_filter",
        "candidate_budget_is_deterministic_post_filter_selection",
        "artifact_only_no_schedule_mutation"
      ],
      "items" => %{
        "enum" => [
          "requires_precomputed_refreshed_event_results",
          "sampled_window_boundaries",
          "thin_resource_filter",
          "thin_ground_network_filter",
          "candidate_budget_is_deterministic_post_filter_selection",
          "artifact_only_no_schedule_mutation"
        ],
        "type" => "string"
      }
    }

  field :source_candidate_refresh_accepted_planning_state, :object,
    check: {Orbital.Campaign.Contracts.CandidateRefreshAcceptedPlanningStateContracts, :validate} do
    field :snapshot_id, :stable_id, required: true
    field :spacecraft_state_count, :integer, required: true, min: 0
    field :accepted_at, :string
    field :maneuver_execution_delta_count, :integer, min: 0
  end

  field :source_candidate_refresh_remaining_horizon, :object,
    check:
      {Orbital.Campaign.CandidateRefresh.WindowChecks,
       :validate_optional_embedded_remaining_horizon} do
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
    field :output_step_s, :number, required: true, schema: %{"exclusiveMinimum" => 0}
    field :duration_s, :number, min: 0
    field :schema_contract, :string, const: "remaining_horizon.v1"
  end

  field :source_candidate_refresh_operational_feedback,
        nested(Orbital.Campaign.Planner.SpecFragments.SourceCandidateRefreshOperationalFeedback),
        message: "must be an object",
        check: {Orbital.Campaign.Contracts.OperationalFeedbackContracts, :validate_at}

  field :source_candidate_refresh_warnings, list_of(:string)

  field :source_validation_records,
        list_of(nested(Orbital.Replanning.CampaignRepairSpec.SourceValidationRecords)),
        check:
          {Orbital.ReplanningEvidence.Contracts.ValidationArtifactValidation,
           :validate_optional_validation_records}

  field :source_refreshed_windows, :map,
    check: {Orbital.Campaign.CandidateRefresh.WindowChecks, :validate_optional_refreshed_windows}

  field :source_window_lineage, :list,
    check:
      {Orbital.Resources.SourceWindowLineage.Checks, :validate_optional_source_window_lineage}

  field :source_freshness_report, :map,
    check: {Orbital.Campaign.CandidateRefresh.FreshnessReportSpec.Checks, :validate_optional}

  field :source_refresh_budget_report, :map,
    check: {Orbital.Campaign.CandidateRefresh.RefreshBudgetReportSpec.Checks, :validate_optional}

  field :source_contact_allocation_report, :map,
    check:
      {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks, :validate_optional_report_at}

  field :source_contact_allocation_summary, :map,
    check: {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks, :validate_optional_summary}

  field :source_contact_allocation_summaries, :list,
    check:
      {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks, :validate_optional_summaries}

  field :source_contact_allocation_station_pressure_summary, :map,
    check:
      {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
       :validate_optional_station_pressure_summary}

  field :source_contact_allocation_station_pressure_summaries, :list,
    check:
      {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
       :validate_optional_station_pressure_summaries}

  field :source_contact_allocation_reservation_conflict_summary, :map,
    check:
      {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
       :validate_optional_reservation_conflict_summary}

  field :source_contact_allocation_reservation_conflict_summaries, :list,
    check:
      {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
       :validate_optional_reservation_conflict_summaries}

  field :source_contact_allocation_capacity_pack_summary, :map,
    check:
      {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
       :validate_optional_capacity_pack_summary}

  field :source_contact_allocation_capacity_pack_summaries, :list,
    check:
      {Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
       :validate_optional_capacity_pack_summaries}

  field :source_contact_allocation_provider_reservation_request_summary, :map
  field :source_contact_allocation_provider_reservation_request_summaries, :list

  field :source_contact_contention_report, :map,
    check:
      {Orbital.Contacts.ContactPlanning.ContactContention.Checks,
       :validate_optional_contention_report}

  field :source_contact_contention_resolution_report, :map,
    check:
      {Orbital.Contacts.ContactPlanning.ContactContention.Checks,
       :validate_optional_contention_resolution_report}

  field :source_contact_contention_resolution_summary, :map,
    check:
      {Orbital.Contacts.ContactPlanning.ContactContention.Checks,
       :validate_optional_contention_resolution_summary}

  field :source_link_capacity_report, :map,
    check: {Orbital.Contacts.ContactPlanning.LinkCapacity.Checks, :validate_optional_report_at}

  field :source_link_capacity_summary, :map,
    check: {Orbital.Contacts.ContactPlanning.LinkCapacity.Checks, :validate_optional_summary_at}

  field :source_relay_data_path_summary, :map,
    check:
      {Orbital.Contacts.ContactPlanning.LinkCapacity.Checks,
       :validate_optional_relay_data_path_summary_at}

  field :source_station_reservation_report, :map,
    check: {Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_report}

  field :source_station_reservation_review_summary, :map,
    check:
      {Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_review_summary}

  field :source_station_reservation_hold_import_readiness_summary, :map,
    check:
      {Orbital.Contacts.GroundNetwork.StationCalendar.Checks,
       :validate_optional_hold_import_readiness_summary}

  field :source_station_reservation_hold_summary, :map,
    check:
      {Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_hold_summary}

  field :source_constraint_report, :map,
    check:
      {Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
       :validate_optional_constraint_report_at}

  field :source_objective_satisfaction_report, :map,
    check:
      {Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
       :validate_optional_objective_satisfaction_report_at}

  field :source_objective_tradeoff_report, :map,
    check:
      {Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
       :validate_optional_objective_tradeoff_report_at}

  field :source_score_term_report, :map,
    check:
      {Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
       :validate_optional_score_term_report_at}

  field :source_timeline_diff_report, :map,
    check:
      {Orbital.Review.Contracts.TimelineArtifactValidation,
       :validate_optional_timeline_diff_report}

  field :source_timeline_diff_summary, :map,
    check:
      {Orbital.Review.Contracts.TimelineArtifactValidation,
       :validate_optional_timeline_diff_summary}

  field :source_timeline_integrity_report, :map,
    check:
      {Orbital.Review.Contracts.TimelineSourceValidation,
       :validate_optional_timeline_integrity_report}

  field :source_timeline_dependency_impact_summary, :map,
    check:
      {Orbital.Review.Contracts.TimelineArtifactValidation,
       :validate_optional_timeline_dependency_impact_summary}

  field :source_timeline_lifecycle_state_summary, :map,
    check:
      {Orbital.Review.Contracts.TimelineArtifactValidation,
       :validate_optional_timeline_lifecycle_state_summary}

  field :source_timeline_activity_precondition_summaries, :list,
    check:
      {Orbital.Review.Contracts.TimelineSourceValidation,
       :validate_optional_timeline_activity_precondition_summaries}

  field :source_timeline_activity_lifecycle_states, :list,
    check:
      {Orbital.Review.Contracts.TimelineSourceValidation,
       :validate_optional_timeline_activity_lifecycle_states}

  field :source_timeline_activity_states, :list,
    check:
      {Orbital.Review.Contracts.TimelineSourceValidation,
       :validate_optional_timeline_activity_states}

  field :source_timeline_preservation_statuses, :list,
    check:
      {Orbital.Review.Contracts.TimelineSourceValidation,
       :validate_optional_timeline_preservation_statuses}

  field :source_timeline_publication_summaries, :list,
    check:
      {Orbital.Review.Contracts.TimelineSourceValidation,
       :validate_optional_timeline_publication_summaries}

  field :source_timeline_preservation_report, :map,
    check:
      {Orbital.Review.Contracts.TimelineSourceValidation,
       :validate_optional_timeline_preservation_report}

  field :source_timeline_transition_application_report, :map,
    check:
      {Orbital.Timeline.TransitionApplicationChecks,
       :validate_optional_timeline_transition_application_report}

  field :source_timeline_transition_application_summary, :map,
    check:
      {Orbital.Timeline.TransitionApplicationChecks,
       :validate_optional_timeline_transition_application_summary_source}

  field :source_operational_timeline_report, :map,
    check:
      {Orbital.Timeline.Contracts.OperationalTimelineValidation,
       :validate_optional_report_at_path}

  field :source_command_window_report, :map,
    check: {Orbital.Review.Contracts.CommandWindowValidation, :validate_optional_report_at_path}

  field :source_maneuver_review_report, :map,
    check:
      {Orbital.Campaign.Contracts.DecisionSupportValidation,
       :validate_optional_maneuver_review_artifact}

  field :source_schema_validation_report, :map,
    check:
      {Orbital.Replanning.Contracts.SchemaOperationsValidation,
       :validate_optional_schema_validation_report}

  field :source_schema_validation_batch_report, :map,
    check:
      {Orbital.Replanning.Contracts.SchemaOperationsValidation,
       :validate_optional_schema_validation_batch_report}

  field :source_model_acceptance_report, :map,
    check:
      {Orbital.ReplanningEvidence.Contracts.ValidationArtifactValidation,
       :validate_optional_model_acceptance_report}

  field :source_validation_safety_case_summary, :map,
    check:
      {Orbital.ReplanningEvidence.Contracts.ValidationArtifactValidation,
       :validate_optional_safety_case_summary}

  field :source_provider_counteroffer_report, :map,
    check: {Orbital.Review.Contracts.ProviderCounterofferValidation, :validate_optional_report}

  field :source_provider_counteroffer_review_summary, :map,
    check:
      {Orbital.Review.Contracts.ProviderCounterofferValidation, :validate_optional_review_summary}

  field :source_provider_counteroffer_plan_impact_summary, :map,
    check:
      {Orbital.Review.Contracts.ProviderCounterofferValidation,
       :validate_optional_plan_impact_summary}

  field :source_provider_counteroffer_import_readiness_summary, :map,
    check:
      {Orbital.Review.Contracts.ProviderCounterofferValidation,
       :validate_optional_import_readiness_summary}

  field :source_station_calendar_provider, :map,
    check:
      {Orbital.Contacts.GroundNetwork.StationCalendar.Checks,
       :validate_optional_calendar_provider}

  field :source_station_calendar_report, :map,
    check:
      {Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_calendar_report}

  field :source_station_calendar_precedence_summary, :map,
    check:
      {Orbital.Contacts.GroundNetwork.StationCalendar.Checks,
       :validate_optional_calendar_precedence_summary}

  field :source_contact_filter_report, contract("contact_filter_report.v2")
  field :source_resource_filter_report, contract("resource_filter_report.v2")
  field :source_resource_filter_summary, contract("resource_filter_summary.v2")
  field :source_resource_projection_report, contract("resource_projection_report.v2")
  field :source_resource_projection_flow_summary, contract("resource_projection_flow_summary.v2")

  field :source_timeline_feedback_report, :map,
    check: {Orbital.Replanning.TimelineFeedback.ReportSpec.Checks, :validate_optional}

  field :objective_tradeoff_report, :map
  field :constraint_report, :map
  field :contact_allocation_report, :map
  field :score_term_report, :map
  field :link_capacity_report, :map

  field :source_candidate_rejection_report, :map,
    check:
      {Orbital.Campaign.CandidateRefresh.CandidateRejectionReportSpec.Checks,
       :validate_optional_report}

  # Cross-field and replay checks the declarations cannot express. Embedded artifacts validate
  # through their own contracts, so the checks tolerate invalid ones.
  def semantic_checks(artifact, _path),
    do: Orbital.Replanning.Contracts.CampaignRepairSpec.Checks.validate([], artifact)
end
