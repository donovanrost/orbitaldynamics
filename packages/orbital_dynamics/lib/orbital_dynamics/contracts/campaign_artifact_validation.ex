defmodule OrbitalDynamics.Contracts.CampaignArtifactValidation do
  @moduledoc false

  alias OrbitalDynamics.Contracts.SchedulerHandoffValidation
  alias OrbitalDynamics.Contracts.CampaignDecisionSupportValidation
  alias OrbitalDynamics.Contracts.CampaignPlanContracts
  alias OrbitalDynamics.Contracts.CampaignRepairContracts
  alias OrbitalDynamics.Contracts.CampaignStrategyContracts
  alias OrbitalDynamics.Contracts.CandidateRefreshReportContracts
  alias OrbitalDynamics.Contracts.CommandWindowValidation
  alias OrbitalDynamics.Contracts.ContactIntentValidation
  alias OrbitalDynamics.Contracts.DecisionSupportValidation
  alias Orbital.Timeline.Contracts.OperationalTimelineValidation
  alias OrbitalDynamics.Contracts.OperatorReviewValidation
  alias Orbital.Governance.Contracts.PolicyValidation
  alias OrbitalDynamics.Contracts.ProviderCounterofferValidation
  alias OrbitalDynamics.Contracts.RealizedStateValidation
  alias Orbital.Resources.Contracts.ResourceValidation
  alias OrbitalDynamics.Contracts.SchemaOperationsValidation
  alias OrbitalDynamics.Contracts.TimelineArtifactValidation
  alias Orbital.Timeline.Contracts.TimelineContextValidation
  alias OrbitalDynamics.Contracts.TimelineSourceValidation
  alias OrbitalDynamics.Contracts.ValidationArtifactValidation

  @campaign_plan "campaign_plan.v2"
  @strategy_recommendation "strategy_recommendation.v2"
  @plan_delta "plan_delta.v2"

  import Orbital.Artifact.PrimitiveValidation,
    only: [require_fields: 4]

  def validate_plan(issues, artifact),
    do:
      CampaignPlanContracts.validate(
        issues,
        artifact,
        required_fields(OrbitalDynamics.Contracts.CampaignPlanSpec, @campaign_plan),
        plan_callbacks()
      )

  def validate_repair(issues, artifact),
    do: CampaignRepairContracts.validate(issues, artifact, repair_callbacks())

  def validate_strategy(issues, artifact) do
    CampaignStrategyContracts.validate(
      issues,
      artifact,
      &OrbitalDynamics.Contracts.OperationalFeedbackContracts.validate/3,
      &validate_branch/3,
      &validate_recommendation/3,
      &CampaignDecisionSupportValidation.validate_optional_branch_comparison_report/2,
      &DecisionSupportValidation.validate_optional_ranking_comparison_report/2,
      &OperatorReviewValidation.validate_optional_package/2
    )
  end

  def validate_recommendation_artifact(issues, path, recommendation) do
    issues
    |> require_fields(
      path,
      recommendation,
      required_fields(
        OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec,
        @strategy_recommendation
      )
    )
    |> validate_recommendation(path, recommendation)
  end

  def validate_delta_artifact(issues, path, delta) do
    issues
    |> require_fields(
      path,
      delta,
      required_fields(OrbitalDynamics.CampaignPlanner.PlanDeltaSpec, @plan_delta)
    )
    |> OrbitalDynamics.CampaignPlanner.PlanDeltaSpec.Checks.validate(path, delta)
  end

  def validate_branch(issues, path, branch),
    do: OrbitalDynamics.CampaignPlanner.StrategyBranchSpec.Checks.validate(issues, path, branch)

  def validate_recommendation(issues, path, recommendation) do
    OrbitalDynamics.Contracts.StrategyRecommendationContracts.validate(
      issues,
      path,
      recommendation,
      &Orbital.Activity.Contracts.BranchEventContracts.validate_summary_fields/3,
      &Orbital.Activity.Contracts.ScopedDownlinkContextContracts.validate/3
    )
  end

  defp plan_callbacks do
    [
      require_fields: &Orbital.Artifact.PrimitiveValidation.require_fields/4,
      validate_stable_ids: &Orbital.Artifact.StableIdValidation.validate_stable_ids/4,
      expect_equal: &Orbital.Artifact.PrimitiveValidation.expect_equal/5,
      expect_type: &Orbital.Artifact.PrimitiveValidation.expect_type/5,
      expect_optional_type: &Orbital.Artifact.PrimitiveValidation.expect_optional_type/5,
      validate_optional_contact_contention_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_report/2,
      validate_optional_contact_contention_resolution_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_resolution_report/2,
      validate_optional_station_calendar_report:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_calendar_report/2,
      validate_optional_objective_tradeoff_report:
        &CampaignDecisionSupportValidation.validate_optional_objective_tradeoff_report/2,
      validate_optional_objective_satisfaction_report:
        &CampaignDecisionSupportValidation.validate_optional_objective_satisfaction_report/2,
      validate_optional_operational_timeline_report:
        &OperationalTimelineValidation.validate_optional_report/2,
      validate_optional_timeline_transition_application_report:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_report/3,
      validate_optional_operator_review_package:
        &OperatorReviewValidation.validate_optional_package/2,
      validate_optional_operational_readiness_report:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_readiness_report/3,
      validate_optional_quality_gate_report:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_quality_gate_report/3,
      validate_optional_optimizer_contract:
        &DecisionSupportValidation.validate_optional_optimizer_contract/2,
      validate_optional_constraint_report:
        &CampaignDecisionSupportValidation.validate_optional_constraint_report/2,
      validate_optional_contact_allocation_report:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_report/2,
      validate_optional_scheduler_handoff_manifest:
        &SchedulerHandoffValidation.validate_optional_manifest/2,
      validate_optional_command_window_report:
        &CommandWindowValidation.validate_optional_report/2,
      validate_optional_link_capacity_report:
        &Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_report/2,
      validate_optional_resource_projection_report:
        &ResourceValidation.validate_optional_resource_projection_report/3,
      validate_optional_resource_projection_flow_summary:
        &ResourceValidation.validate_optional_resource_projection_flow_summary/3,
      validate_optional_timeline_activity_precondition_summaries:
        &TimelineSourceValidation.validate_optional_timeline_activity_precondition_summaries/3,
      validate_optional_timeline_integrity_report:
        &TimelineSourceValidation.validate_optional_timeline_integrity_report/3,
      validate_optional_resource_filter_report:
        &ResourceValidation.validate_optional_resource_filter_report/3,
      validate_optional_score_term_report:
        &CampaignDecisionSupportValidation.validate_optional_score_term_report/2,
      validate_rows: &Orbital.Artifact.CollectionValidation.validate_rows/4,
      validate_activity: &Orbital.Activity.Contracts.ActivityContracts.validate/3,
      validate_proposed_contact: &OrbitalDynamics.Contracts.ProposedContactContracts.validate/3,
      validate_contact_intent: &OrbitalDynamics.Contracts.ContactIntentContracts.validate/3,
      validate_optional_contact_filter_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_filter_report/2
    ]
  end

  defp repair_callbacks do
    [
      require_fields: &Orbital.Artifact.PrimitiveValidation.require_fields/4,
      validate_stable_ids: &Orbital.Artifact.StableIdValidation.validate_stable_ids/4,
      expect_equal: &Orbital.Artifact.PrimitiveValidation.expect_equal/5,
      expect_type: &Orbital.Artifact.PrimitiveValidation.expect_type/5,
      expect_optional_type: &Orbital.Artifact.PrimitiveValidation.expect_optional_type/5,
      validate_string_list_items:
        &Orbital.Artifact.PrimitiveValidation.validate_string_list_items/4,
      validate_optional_embedded_remaining_horizon:
        &OrbitalDynamics.CandidateRefresh.WindowChecks.validate_optional_embedded_remaining_horizon/3,
      validate_optional_candidate_refresh_model_limits:
        &OrbitalDynamics.Contracts.CandidateRefreshModelLimitContracts.validate/3,
      validate_optional_candidate_refresh_accepted_planning_state:
        &OrbitalDynamics.Contracts.CandidateRefreshAcceptedPlanningStateContracts.validate/3,
      validate_optional_operational_feedback_at:
        &OrbitalDynamics.Contracts.OperationalFeedbackContracts.validate_at/3,
      expect_one_of: &Orbital.Artifact.PrimitiveValidation.expect_one_of/5,
      validate_optional_stable_ids:
        &Orbital.Artifact.StableIdValidation.validate_optional_stable_ids/4,
      validate_realized_state_snapshot:
        &OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec.Checks.validate/3,
      validate_optional_source_realized_state_snapshot:
        &RealizedStateValidation.validate_optional_snapshot/3,
      validate_rows: &Orbital.Artifact.CollectionValidation.validate_rows/4,
      validate_optional_rows: &Orbital.Artifact.CollectionValidation.validate_optional_rows/4,
      validate_activity: &Orbital.Activity.Contracts.ActivityContracts.validate/3,
      validate_candidate_activity:
        &OrbitalDynamics.CandidateRefresh.CandidateActivitySpec.Checks.validate/3,
      validate_policy_rule_match: &PolicyValidation.validate_rule_match/3,
      validate_contact_intent: &OrbitalDynamics.Contracts.ContactIntentContracts.validate/3,
      validate_optional_contact_intent_summary:
        &ContactIntentValidation.validate_optional_summary/3,
      validate_resource_summary: &Orbital.Resources.ResourceSummary.ReportSpec.Checks.validate/3,
      validate_optional_contact_filter_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_filter_report/3,
      validate_optional_resource_filter_report:
        &ResourceValidation.validate_optional_resource_filter_report/3,
      validate_optional_resource_filter_summary:
        &ResourceValidation.validate_optional_resource_filter_summary/3,
      validate_optional_resource_projection_report:
        &ResourceValidation.validate_optional_resource_projection_report/3,
      validate_optional_resource_projection_flow_summary:
        &ResourceValidation.validate_optional_resource_projection_flow_summary/3,
      validate_optional_timeline_feedback_report:
        &OrbitalDynamics.TimelineFeedback.ReportSpec.Checks.validate_optional/3,
      validate_optional_timeline_diff_report:
        &TimelineArtifactValidation.validate_optional_timeline_diff_report/3,
      validate_optional_timeline_diff_summary:
        &TimelineArtifactValidation.validate_optional_timeline_diff_summary/3,
      validate_optional_timeline_integrity_report:
        &TimelineSourceValidation.validate_optional_timeline_integrity_report/3,
      validate_optional_timeline_dependency_impact_summary:
        &TimelineArtifactValidation.validate_optional_timeline_dependency_impact_summary/3,
      validate_optional_timeline_lifecycle_state_summary:
        &TimelineArtifactValidation.validate_optional_timeline_lifecycle_state_summary/3,
      validate_optional_timeline_activity_precondition_summaries:
        &TimelineSourceValidation.validate_optional_timeline_activity_precondition_summaries/3,
      validate_optional_timeline_activity_lifecycle_states:
        &TimelineSourceValidation.validate_optional_timeline_activity_lifecycle_states/3,
      validate_optional_timeline_activity_states:
        &TimelineSourceValidation.validate_optional_timeline_activity_states/3,
      validate_optional_timeline_preservation_statuses:
        &TimelineSourceValidation.validate_optional_timeline_preservation_statuses/3,
      validate_optional_timeline_publication_summaries:
        &TimelineSourceValidation.validate_optional_timeline_publication_summaries/3,
      validate_optional_timeline_preservation_report:
        &TimelineSourceValidation.validate_optional_timeline_preservation_report/3,
      validate_optional_source_operational_timeline_report:
        &OperationalTimelineValidation.validate_optional_report_at_path/3,
      validate_optional_operational_timeline_report:
        &OperationalTimelineValidation.validate_optional_report/2,
      validate_optional_timeline_transition_application_report:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_report/3,
      validate_optional_timeline_transition_application_summary_source:
        &Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_summary_source/3,
      validate_optional_source_command_window_report:
        &CommandWindowValidation.validate_optional_report_at_path/3,
      validate_optional_source_maneuver_review_report:
        &DecisionSupportValidation.validate_optional_maneuver_review_artifact/3,
      validate_optional_command_window_report:
        &CommandWindowValidation.validate_optional_report/2,
      validate_optional_operator_review_package:
        &OperatorReviewValidation.validate_optional_package/2,
      validate_optional_scheduler_handoff_manifest:
        &SchedulerHandoffValidation.validate_optional_manifest/2,
      validate_optional_operational_readiness_report:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_readiness_report/3,
      validate_optional_operational_import_eligibility_summary:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_import_eligibility_summary/3,
      validate_optional_operational_readiness_gate_summary:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_readiness_gate_summary/3,
      validate_optional_operational_execution_boundary_summary:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_execution_boundary_summary/3,
      validate_optional_operational_quality_gate_summary:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_quality_gate_summary/3,
      validate_optional_operational_quality_gate_unavailable_resource_summary:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_quality_gate_unavailable_resource_summary/3,
      validate_optional_operational_quality_gate_operator_training_summary:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_quality_gate_operator_training_summary/3,
      validate_optional_operational_quality_gate_schema_validation_summary:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_quality_gate_schema_validation_summary/3,
      validate_optional_operational_quality_gate_import_readiness_summary:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_operational_quality_gate_import_readiness_summary/3,
      validate_optional_quality_gate_report:
        &OrbitalDynamics.OperationalReadiness.Checks.validate_optional_quality_gate_report/3,
      validate_optional_schema_validation_report:
        &SchemaOperationsValidation.validate_optional_schema_validation_report/3,
      validate_optional_schema_validation_batch_report:
        &SchemaOperationsValidation.validate_optional_schema_validation_batch_report/3,
      validate_optional_model_acceptance_report:
        &ValidationArtifactValidation.validate_optional_model_acceptance_report/3,
      validate_optional_safety_case_summary:
        &ValidationArtifactValidation.validate_optional_safety_case_summary/3,
      validate_optional_provider_counteroffer_report:
        &ProviderCounterofferValidation.validate_optional_report/3,
      validate_optional_provider_counteroffer_review_summary:
        &ProviderCounterofferValidation.validate_optional_review_summary/3,
      validate_optional_provider_counteroffer_plan_impact_summary:
        &ProviderCounterofferValidation.validate_optional_plan_impact_summary/3,
      validate_optional_provider_counteroffer_import_readiness_summary:
        &ProviderCounterofferValidation.validate_optional_import_readiness_summary/3,
      validate_optional_objective_tradeoff_report:
        &CampaignDecisionSupportValidation.validate_optional_objective_tradeoff_report/2,
      validate_optional_source_objective_tradeoff_report:
        &CampaignDecisionSupportValidation.validate_optional_objective_tradeoff_report_at/3,
      validate_optional_constraint_report:
        &CampaignDecisionSupportValidation.validate_optional_constraint_report/2,
      validate_optional_source_constraint_report:
        &CampaignDecisionSupportValidation.validate_optional_constraint_report_at/3,
      validate_optional_source_objective_satisfaction_report:
        &CampaignDecisionSupportValidation.validate_optional_objective_satisfaction_report_at/3,
      validate_optional_contact_allocation_report:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_report/2,
      validate_optional_score_term_report:
        &CampaignDecisionSupportValidation.validate_optional_score_term_report/2,
      validate_optional_source_score_term_report:
        &CampaignDecisionSupportValidation.validate_optional_score_term_report_at/3,
      validate_optional_link_capacity_report:
        &Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_report/2,
      validate_optional_source_link_capacity_report:
        &Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_report_at/3,
      validate_optional_source_link_capacity_summary:
        &Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_summary_at/3,
      validate_optional_source_relay_data_path_summary:
        &Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_relay_data_path_summary_at/3,
      validate_optional_candidate_diff_report:
        &OrbitalDynamics.CandidateRefresh.DiffChecks.validate_optional_report/3,
      validate_optional_candidate_refresh_provenance:
        &CandidateRefreshReportContracts.validate_optional_provenance/3,
      validate_optional_validation_records:
        &ValidationArtifactValidation.validate_optional_validation_records/3,
      validate_optional_source_window_lineage:
        &Orbital.Resources.Contracts.SourceWindowLineageContracts.validate_optional_source_window_lineage/3,
      validate_optional_source_refreshed_windows:
        &OrbitalDynamics.CandidateRefresh.WindowChecks.validate_optional_refreshed_windows/3,
      validate_optional_candidate_rejection_report:
        &OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec.Checks.validate_optional_report/3,
      validate_optional_freshness_report:
        &OrbitalDynamics.CandidateRefresh.FreshnessReportSpec.Checks.validate_optional/3,
      validate_optional_refresh_budget_report:
        &OrbitalDynamics.CandidateRefresh.RefreshBudgetReportSpec.Checks.validate_optional/3,
      validate_optional_source_contact_allocation_report:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_report_at/3,
      validate_optional_source_contact_allocation_summary:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_summary/3,
      validate_optional_source_contact_allocation_summaries:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_summaries/3,
      validate_optional_source_contact_allocation_station_pressure_summary:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_station_pressure_summary/3,
      validate_optional_source_contact_allocation_station_pressure_summaries:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_station_pressure_summaries/3,
      validate_optional_source_contact_allocation_reservation_conflict_summary:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_reservation_conflict_summary/3,
      validate_optional_source_contact_allocation_reservation_conflict_summaries:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_reservation_conflict_summaries/3,
      validate_optional_source_contact_allocation_capacity_pack_summary:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_capacity_pack_summary/3,
      validate_optional_source_contact_allocation_capacity_pack_summaries:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_capacity_pack_summaries/3,
      validate_optional_source_contact_allocation_provider_reservation_request_summary:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_provider_reservation_request_summary/3,
      validate_optional_source_contact_allocation_provider_reservation_request_summaries:
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_provider_reservation_request_summaries/3,
      validate_optional_source_contact_contention_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_report/3,
      validate_optional_source_contact_contention_resolution_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_resolution_report/3,
      validate_optional_source_contact_contention_resolution_summary:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_resolution_summary/3,
      validate_optional_source_station_reservation_report:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_report/3,
      validate_optional_source_station_reservation_review_summary:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_review_summary/3,
      validate_optional_source_station_reservation_hold_import_readiness_summary:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_hold_import_readiness_summary/3,
      validate_optional_source_station_reservation_hold_summary:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_hold_summary/3,
      validate_optional_source_station_calendar_precedence_summary:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_calendar_precedence_summary/3,
      validate_optional_source_station_calendar_provider:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_calendar_provider/3,
      validate_optional_station_calendar_report:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_calendar_report/3,
      validate_plan_delta: &OrbitalDynamics.CampaignPlanner.PlanDeltaSpec.Checks.validate/3,
      validate_approval_requirement: &PolicyValidation.validate_approval_requirement/3,
      validate_policy_decision: &PolicyValidation.validate_decision/3,
      require_nested: &Orbital.Artifact.PrimitiveValidation.require_nested/4,
      validate_optional_timeline_protection_summary:
        &TimelineContextValidation.validate_optional_timeline_protection_summary/4,
      expect_field_equals_with_message:
        &Orbital.Artifact.PrimitiveValidation.expect_field_equals/6
    ]
  end

  defp required_fields(registry_module, contract_name) do
    registry_module.contracts()
    |> Orbital.Artifact.ContractRegistry.fetch!(contract_name)
    |> Map.fetch!("required_fields")
  end
end
