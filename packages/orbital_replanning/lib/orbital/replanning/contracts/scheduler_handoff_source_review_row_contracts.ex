defmodule Orbital.Replanning.Contracts.SchedulerHandoffSourceReviewRowContracts do
  @moduledoc false

  alias Orbital.Activity.Contracts.BranchEventContracts
  alias Orbital.Activity.Contracts.ChangeFieldContracts
  alias Orbital.Artifact.PrimitiveValidation
  alias Orbital.Artifact.StableIdValidation
  alias Orbital.Campaign.Contracts.DecisionSupportValidation
  alias Orbital.Campaign.Contracts.SourceEvidenceValidation
  alias Orbital.Contacts.Contracts.StationCalendarHandoffContracts
  alias Orbital.Governance.Contracts.PolicyValidation
  alias Orbital.Replanning.Contracts.StrategyHandoffContracts
  alias Orbital.Review.Contracts.CandidateHandoffContracts
  alias Orbital.Review.Contracts.CommandWindowManeuverHandoffContracts
  alias Orbital.Review.Contracts.ContactAllocationHandoffContracts
  alias Orbital.Review.Contracts.ContactContentionHandoffContracts
  alias Orbital.Review.Contracts.ContactReviewHandoffContracts
  alias Orbital.Review.Contracts.LinkCapacityHandoffContracts
  alias Orbital.Review.Contracts.OperationalReadinessHandoffContracts
  alias Orbital.Review.Contracts.OptimizationHandoffContracts
  alias Orbital.Review.Contracts.PolicyPlanHandoffContracts
  alias Orbital.Review.Contracts.QualityGateHandoffContracts
  alias Orbital.Review.Contracts.ResourceProjectionHandoffContracts
  alias Orbital.Review.Contracts.RiskFeedbackHandoffContracts
  alias Orbital.Review.Contracts.SourceReviewHandoffContracts
  alias Orbital.Review.Contracts.SuppressionHandoffContracts
  alias Orbital.Review.Contracts.TimelineHandoffContracts
  alias Orbital.Review.Contracts.TimelineSourceValidation
  alias Orbital.Timeline.Contracts.HandoffFieldContracts
  alias Orbital.Timeline.Contracts.TimelineContextValidation
  alias Orbital.Timeline.TransitionApplicationChecks

  @stable_id_fields [
    "spacecraft_id",
    "policy_bundle_id",
    "rule_id",
    "first_resource_pressure_activity_id",
    "source_target_id",
    "source_window_id",
    "replacement_candidate_id",
    "replacement_source_window_id"
  ]

  def validate(issues, _path, nil), do: issues

  def validate(issues, path, %{} = row) do
    capability = Orbital.Review.OperationalReadiness.capabilities()

    issues
    |> PrimitiveValidation.expect_optional_one_of(
      path,
      row,
      "analysis_mode",
      capability.analysis_modes
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "analysis_mode_source", :binary)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_quality_gate_row", :map)
    |> OperationalReadinessHandoffContracts.validate_gate_matches_source(path, row)
    |> QualityGateHandoffContracts.validate_row_matches_source(path, row)
    |> OperationalReadinessHandoffContracts.validate_report_matches_source(
      path,
      row
    )
    |> QualityGateHandoffContracts.validate_report_matches_source(path, row)
    |> BranchEventContracts.validate_summary_fields(path, row)
    |> HandoffFieldContracts.validate_observation_quality_handoff_fields(path, row)
    |> HandoffFieldContracts.validate_feedback_maneuver_handoff_fields(path, row)
    |> HandoffFieldContracts.validate_link_handoff_fields(path, row)
    |> HandoffFieldContracts.validate_resource_availability_variance_fields(path, row)
    |> HandoffFieldContracts.validate_completion_fraction_fields(path, row)
    |> HandoffFieldContracts.validate_eclipse_lighting_handoff_fields(path, row)
    |> HandoffFieldContracts.validate_thermal_handoff_fields(path, row)
    |> PrimitiveValidation.expect_optional_probability(path, row, "attitude_confidence")
    |> TransitionApplicationChecks.validate_selected_timeline_integrity_fields(path, row)
    |> StableIdValidation.validate_stable_ids(path, row, @stable_id_fields)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_target", :map)
    |> PrimitiveValidation.expect_optional_number(path, row, "target_latitude_deg")
    |> PrimitiveValidation.expect_optional_number(path, row, "target_longitude_deg")
    |> PrimitiveValidation.expect_optional_number(path, row, "target_minimum_elevation_deg")
    |> PrimitiveValidation.expect_optional_number(path, row, "target_priority")
    |> PrimitiveValidation.expect_optional_type(path, row, "target_priority_source", :binary)
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "target_priority_objective_ids",
      :list
    )
    |> StableIdValidation.validate_optional_stable_id_list(
      path,
      row,
      "target_priority_objective_ids"
    )
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "target_priority_objective_type",
      :binary
    )
    |> ChangeFieldContracts.validate_semantic_change_details(path, row)
    |> ChangeFieldContracts.validate_changed_fields(path, row)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_requirement", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_policy_decision", :map)
    |> PolicyValidation.validate_optional_decision_evidence(
      "#{path}.source_policy_decision",
      Map.get(row, "source_policy_decision")
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "source_policy_escalation", :map)
    |> PolicyValidation.validate_optional_escalation(
      path,
      row,
      "source_policy_escalation"
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "source_contact_suppression", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_resource_suppression", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_candidate_rejection", :map)
    |> Orbital.Campaign.CandidateRefresh.CandidateRejectionReportSpec.Checks.validate_optional_source_row(
      path <> ".source_candidate_rejection",
      Map.get(row, "source_candidate_rejection")
    )
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_timeline_dependency_impact",
      :map
    )
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_timeline_publication_summary",
      :map
    )
    |> TimelineSourceValidation.validate_optional_timeline_dependency_impact_source_row(
      path <> ".source_timeline_dependency_impact",
      Map.get(row, "source_timeline_dependency_impact")
    )
    |> TimelineHandoffContracts.validate_optional_timeline_publication_summary_source(
      path <> ".source_timeline_publication_summary",
      Map.get(row, "source_timeline_publication_summary")
    )
    |> TimelineHandoffContracts.validate_timeline_publication_matches_source_summary(path, row)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_link_capacity", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_resource_projection", :map)
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_resource_projection_flow_summary",
      :map
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "source_branch_comparison", :map)
    |> DecisionSupportValidation.validate_optional_branch_comparison_source_row(
      path <> ".source_branch_comparison",
      Map.get(row, "source_branch_comparison")
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "source_pareto_frontier", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_ranking_comparison", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_command_window", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_maneuver_review", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_timeline_diff", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_contention_group", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_invalid_contact_input", :map)
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_station_calendar_review",
      :map
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "source_feedback", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_delta", :map)
    |> SourceEvidenceValidation.validate_fields(path, row)
    |> SourceEvidenceValidation.validate_freshness_status_matches(path, row)
    |> SourceReviewHandoffContracts.validate_refresh_budget_matches_source(path, row)
    |> SourceEvidenceValidation.validate_schema_validation_status_matches(path, row)
    |> SourceEvidenceValidation.validate_execution_status_matches(path, row)
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_operational_readiness_resource_context(
      path,
      row
    )
    |> ResourceProjectionHandoffContracts.validate_battery_handoff_fields(path, row)
    |> ResourceProjectionHandoffContracts.validate_remaining_handoff_fields(path, row)
    |> ResourceProjectionHandoffContracts.validate_battery_handoff_matches_source(
      path,
      row
    )
    |> ResourceProjectionHandoffContracts.validate_count_handoff_matches_source(path, row)
    |> ResourceProjectionHandoffContracts.validate_flow_summary_context_matches_source(
      path,
      row
    )
    |> LinkCapacityHandoffContracts.validate_count_lists(path, row)
    |> LinkCapacityHandoffContracts.validate_matches_source(path, row)
    |> ContactAllocationHandoffContracts.validate_allocation_fields(path, row)
    |> ContactAllocationHandoffContracts.validate_allocation_matches_source(path, row)
    |> CommandWindowManeuverHandoffContracts.validate_command_window_matches_source(path, row)
    |> CommandWindowManeuverHandoffContracts.validate_maneuver_review_matches_source(path, row)
    |> TimelineHandoffContracts.validate_timeline_diff_matches_source(path, row)
    |> TimelineHandoffContracts.validate_timeline_transition_application_matches_source(
      path,
      row
    )
    |> CandidateHandoffContracts.validate_candidate_rejection_matches_source(path, row)
    |> CandidateHandoffContracts.validate_candidate_diff_matches_source(path, row)
    |> OptimizationHandoffContracts.validate_constraint_matches_source(path, row)
    |> OptimizationHandoffContracts.validate_objective_satisfaction_matches_source(path, row)
    |> OptimizationHandoffContracts.validate_score_term_matches_source(path, row)
    |> OptimizationHandoffContracts.validate_objective_tradeoff_matches_source(path, row)
    |> PolicyPlanHandoffContracts.validate_approval_requirement_matches_source(path, row)
    |> PolicyPlanHandoffContracts.validate_plan_delta_matches_source(path, row)
    |> RiskFeedbackHandoffContracts.validate_risk_explanation_matches_source(path, row)
    |> TimelineHandoffContracts.validate_operational_timeline_matches_source(path, row)
    |> StrategyHandoffContracts.validate_strategy_recommendation_matches_source(path, row)
    |> StrategyHandoffContracts.validate_strategy_tradeoff_matches_source(path, row)
    |> StrategyHandoffContracts.validate_ranking_comparison_matches_source(path, row)
    |> StrategyHandoffContracts.validate_pareto_frontier_matches_source(path, row)
    |> RiskFeedbackHandoffContracts.validate_realized_feedback_matches_source(path, row)
    |> ContactReviewHandoffContracts.validate_provider_counteroffer_matches_source(path, row)
    |> ContactReviewHandoffContracts.validate_contact_intent_matches_source(path, row)
    |> StationCalendarHandoffContracts.validate_matches_source(path, row)
    |> ContactAllocationHandoffContracts.validate_provider_calendar_contention_matches_source(
      path,
      row
    )
    |> StationCalendarHandoffContracts.validate_count_lists(path, row)
    |> SuppressionHandoffContracts.validate_duplicate_row_fields(path, row)
    |> SuppressionHandoffContracts.validate_matches_source(path, row)
    |> ContactContentionHandoffContracts.validate_matches_source(path, row)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_window_id", :binary)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_window_type", :binary)
    |> Orbital.Resources.SourceWindowLineage.Checks.validate_optional_source_window(
      path,
      row,
      "source_window"
    )
    |> Orbital.Resources.SourceWindowLineage.Checks.validate_optional_source_window_lineage(
      path,
      row,
      "source_window_lineage"
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "replacement_candidate_id", :binary)
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "replacement_source_window_id",
      :binary
    )
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "replacement_source_window_type",
      :binary
    )
    |> Orbital.Resources.SourceWindowLineage.Checks.validate_optional_source_window(
      path,
      row,
      "replacement_source_window"
    )
    |> Orbital.Resources.SourceWindowLineage.Checks.validate_optional_source_window_lineage(
      path,
      row,
      "replacement_source_window_lineage"
    )
    |> Orbital.Review.Contracts.ReviewRowLinkContracts.validate(path, row)
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_capacity_pack_group(
      path,
      row
    )
    |> ContactAllocationHandoffContracts.validate_capacity_pack_matches_source(
      path,
      row
    )
    |> HandoffFieldContracts.validate_station_capacity_fraction_fields(path, row)
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_timeline_diff_summary",
      :map
    )
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_timeline_transition_application_summary",
      :map
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "source_timeline_application", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_timeline_integrity", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "timeline_link", :map)
    |> TimelineContextValidation.validate_optional_timeline_link(path, row, "timeline_link")
    |> PrimitiveValidation.expect_optional_type(path, row, "source_timeline_identity", :map)
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "replacement_timeline_identity",
      :map
    )
    |> TimelineContextValidation.validate_optional_timeline_identity(
      path,
      row,
      "source_timeline_identity"
    )
    |> TimelineContextValidation.validate_optional_timeline_identity(
      path,
      row,
      "replacement_timeline_identity"
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "source_timeline_protection", :map)
    |> TimelineContextValidation.validate_optional_timeline_protection_summary(
      path,
      row,
      "source_timeline_protection"
    )
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_timeline_activity_state",
      :map
    )
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_timeline_lifecycle_state",
      :map
    )
    |> PrimitiveValidation.expect_optional_type(
      path,
      row,
      "source_timeline_activity_precondition_summary",
      :map
    )
    |> TimelineSourceValidation.validate_optional_timeline_activity_state_source(
      path <> ".source_timeline_activity_state",
      Map.get(row, "source_timeline_activity_state")
    )
    |> TimelineSourceValidation.validate_optional_timeline_lifecycle_state_source_row(
      path <> ".source_timeline_lifecycle_state",
      Map.get(row, "source_timeline_lifecycle_state")
    )
    |> TimelineSourceValidation.validate_optional_timeline_activity_precondition_summary_source(
      path <> ".source_timeline_activity_precondition_summary",
      Map.get(row, "source_timeline_activity_precondition_summary")
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "source_timeline_preservation", :map)
    |> TimelineSourceValidation.validate_optional_timeline_preservation_source_row(
      path <> ".source_timeline_preservation",
      Map.get(row, "source_timeline_preservation")
    )
    |> PrimitiveValidation.expect_optional_type(path, row, "import_activity_context", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "source_activity_context", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "realized_activity_context", :map)
    |> PrimitiveValidation.expect_optional_type(path, row, "replacement_activity_context", :map)
    |> TimelineContextValidation.validate_optional_activity_context(
      path,
      row,
      "import_activity_context"
    )
    |> TimelineContextValidation.validate_optional_activity_context(
      path,
      row,
      "source_activity_context"
    )
    |> TimelineContextValidation.validate_optional_activity_context(
      path,
      row,
      "realized_activity_context"
    )
    |> TimelineContextValidation.validate_optional_activity_context(
      path,
      row,
      "replacement_activity_context"
    )
    |> TimelineSourceValidation.validate_optional_timeline_diff_summary_source(
      path <> ".source_timeline_diff_summary",
      Map.get(row, "source_timeline_diff_summary")
    )
    |> TransitionApplicationChecks.validate_optional_timeline_transition_application_summary_source(
      path <> ".source_timeline_transition_application_summary",
      Map.get(row, "source_timeline_transition_application_summary")
    )
    |> TransitionApplicationChecks.validate_optional_timeline_transition_application_row(
      path <> ".source_timeline_application",
      Map.get(row, "source_timeline_application")
    )
    |> TransitionApplicationChecks.validate_optional_timeline_integrity_source_row(
      path <> ".source_timeline_integrity",
      Map.get(row, "source_timeline_integrity")
    )
  end

  def validate(issues, path, _row) do
    [error(path, "must be an object") | issues]
  end

  defp error(path, message),
    do: apply(&PrimitiveValidation.error/2, [path, message])
end
