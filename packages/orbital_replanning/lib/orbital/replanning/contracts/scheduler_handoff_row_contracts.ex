defmodule Orbital.Replanning.Contracts.SchedulerHandoffRowContracts do
  @moduledoc false

  alias Orbital.Activity.Contracts.BranchEventContracts
  alias Orbital.Activity.Contracts.ChangeFieldContracts
  alias Orbital.Activity.Contracts.ScopedDownlinkContextContracts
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

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      expect_field_at_least: 5,
      expect_one_of: 5,
      expect_optional_integer: 4,
      expect_optional_number: 4,
      expect_optional_one_of: 5,
      expect_optional_type: 5,
      require_fields: 4,
      validate_number_list_items: 4,
      validate_string_list_items: 4
    ]

  import Orbital.Artifact.StableIdValidation,
    only: [validate_optional_stable_id_list: 4, validate_stable_ids: 4]

  @required_fields ["id", "rank", "import_action", "import_status"]

  @stable_id_fields [
    "id",
    "activity_id",
    "target_id",
    "source_target_id",
    "source_review_row_id",
    "scheduler_handoff_id",
    "spacecraft_id",
    "policy_bundle_id",
    "rule_id",
    "ground_station_id",
    "station_calendar_entry_id",
    "station_calendar_provider_id",
    "station_calendar_provider_entry_id",
    "first_resource_pressure_activity_id",
    "first_resource_pressure_station_calendar_provider_id",
    "first_resource_pressure_station_calendar_provider_entry_id",
    "first_resource_pressure_source_window_id",
    "replacement_activity_id",
    "replacement_candidate_id",
    "source_window_id",
    "replacement_source_window_id"
  ]

  def validate_import_station_and_target_fields(issues, path, row, capability) do
    issues
    |> require_fields(path, row, @required_fields)
    |> validate_stable_ids(path, row, @stable_id_fields)
    |> expect_optional_integer(path, row, "rank")
    |> expect_one_of(path, row, "import_action", capability.import_actions)
    |> expect_one_of(path, row, "import_status", capability.import_statuses)
    |> expect_optional_one_of(
      path,
      row,
      "scheduler_handoff_status",
      capability.scheduler_handoff_statuses
    )
    |> expect_optional_one_of(
      path,
      row,
      "source_scheduler_handoff_status",
      capability.scheduler_handoff_statuses
    )
    |> expect_optional_one_of(
      path,
      row,
      "replacement_scheduler_handoff_status",
      capability.scheduler_handoff_statuses
    )
    |> expect_optional_one_of(
      path,
      row,
      "contact_intent_gate_status",
      ["auto_approvable", "operator_review_required", "blocked_by_policy"]
    )
    |> validate_station_calendar_fields(path, row)
    |> StationCalendarHandoffContracts.validate_count_lists(path, row)
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_capacity_pack_group(
      path,
      row
    )
    |> ContactAllocationHandoffContracts.validate_capacity_pack_matches_source(
      path,
      row
    )
    |> HandoffFieldContracts.validate_station_capacity_fraction_fields(path, row)
    |> SuppressionHandoffContracts.validate_duplicate_row_fields(path, row)
    |> ScopedDownlinkContextContracts.validate(path, row)
    |> HandoffFieldContracts.validate_observation_quality_handoff_fields(path, row)
    |> HandoffFieldContracts.validate_feedback_maneuver_handoff_fields(path, row)
    |> HandoffFieldContracts.validate_link_handoff_fields(path, row)
    |> HandoffFieldContracts.validate_resource_availability_variance_fields(path, row)
    |> HandoffFieldContracts.validate_eclipse_lighting_handoff_fields(path, row)
    |> HandoffFieldContracts.validate_thermal_handoff_fields(path, row)
    |> BranchEventContracts.validate_summary_fields(path, row)
    |> validate_target_and_candidate_diff_fields(path, row)
  end

  def validate_source_context_fields(issues, path, row) do
    issues
    |> expect_optional_type(path, row, "source_requirement", :map)
    |> expect_optional_type(path, row, "source_policy_decision", :map)
    |> PolicyValidation.validate_optional_decision_evidence(
      "#{path}.source_policy_decision",
      Map.get(row, "source_policy_decision")
    )
    |> expect_optional_type(path, row, "source_policy_escalation", :map)
    |> PolicyValidation.validate_optional_escalation(
      path,
      row,
      "source_policy_escalation"
    )
    |> expect_optional_type(path, row, "source_contact_suppression", :map)
    |> expect_optional_type(path, row, "source_resource_suppression", :map)
    |> expect_optional_type(path, row, "source_candidate_rejection", :map)
    |> Orbital.Campaign.CandidateRefresh.CandidateRejectionReportSpec.Checks.validate_optional_source_row(
      path <> ".source_candidate_rejection",
      Map.get(row, "source_candidate_rejection")
    )
    |> expect_optional_type(path, row, "source_link_capacity", :map)
    |> expect_optional_type(path, row, "source_resource_projection", :map)
    |> expect_optional_type(
      path,
      row,
      "source_resource_projection_flow_summary",
      :map
    )
    |> expect_optional_type(path, row, "source_branch_comparison", :map)
    |> DecisionSupportValidation.validate_optional_branch_comparison_source_row(
      path <> ".source_branch_comparison",
      Map.get(row, "source_branch_comparison")
    )
    |> expect_optional_type(path, row, "source_pareto_frontier", :map)
    |> expect_optional_type(path, row, "source_ranking_comparison", :map)
    |> expect_optional_type(path, row, "source_command_window", :map)
    |> expect_optional_type(path, row, "source_maneuver_review", :map)
    |> expect_optional_type(path, row, "source_timeline_diff", :map)
    |> expect_optional_type(path, row, "source_contention_group", :map)
    |> expect_optional_type(path, row, "source_invalid_contact_input", :map)
    |> expect_optional_type(path, row, "source_station_calendar_review", :map)
    |> expect_optional_type(path, row, "source_feedback", :map)
    |> expect_optional_type(path, row, "source_delta", :map)
    |> expect_optional_type(path, row, "source_quality_gate_row", :map)
    |> SourceEvidenceValidation.validate_fields(path, row)
    |> OperationalReadinessHandoffContracts.validate_report_matches_source(path, row)
    |> QualityGateHandoffContracts.validate_report_matches_source(path, row)
    |> SourceEvidenceValidation.validate_freshness_status_matches(path, row)
    |> SourceReviewHandoffContracts.validate_refresh_budget_matches_source(path, row)
    |> SourceEvidenceValidation.validate_schema_validation_status_matches(path, row)
    |> SourceEvidenceValidation.validate_execution_status_matches(path, row)
    |> validate_source_window_context_fields(path, row)
    |> validate_activity_and_timeline_context_fields(path, row)
    |> Orbital.Replanning.Contracts.SchedulerHandoffSourceReviewRowContracts.validate(
      path <> ".source_review_row",
      Map.get(row, "source_review_row")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_operational_readiness_resource_context(
      path,
      row
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_operational_readiness_scheduler_handoff_context(
      path,
      row
    )
  end

  def validate_handoff_and_timeline_source_fields(issues, path, row) do
    issues
    |> OperationalReadinessHandoffContracts.validate_gate_matches_source(path, row)
    |> QualityGateHandoffContracts.validate_row_matches_source(path, row)
    |> OperationalReadinessHandoffContracts.validate_report_matches_source(path, row)
    |> QualityGateHandoffContracts.validate_report_matches_source(path, row)
    |> ResourceProjectionHandoffContracts.validate_battery_handoff_fields(path, row)
    |> ResourceProjectionHandoffContracts.validate_remaining_handoff_fields(path, row)
    |> ResourceProjectionHandoffContracts.validate_battery_handoff_matches_source(path, row)
    |> ResourceProjectionHandoffContracts.validate_count_handoff_matches_source(path, row)
    |> ResourceProjectionHandoffContracts.validate_flow_summary_context_matches_source(
      path,
      row
    )
    |> ResourceProjectionHandoffContracts.validate_scheduler_handoff_source_review_battery_handoff_matches(
      path,
      row
    )
    |> ResourceProjectionHandoffContracts.validate_scheduler_handoff_source_review_count_handoff_matches(
      path,
      row
    )
    |> ResourceProjectionHandoffContracts.validate_scheduler_handoff_source_review_context_handoff_matches(
      path,
      row
    )
    |> SuppressionHandoffContracts.validate_scheduler_handoff_source_review_matches(
      path,
      row
    )
    |> SuppressionHandoffContracts.validate_matches_source(path, row)
    |> ContactContentionHandoffContracts.validate_matches_source(path, row)
    |> ContactContentionHandoffContracts.validate_scheduler_handoff_source_review_matches(
      path,
      row
    )
    |> LinkCapacityHandoffContracts.validate_count_lists(path, row)
    |> LinkCapacityHandoffContracts.validate_matches_source(path, row)
    |> LinkCapacityHandoffContracts.validate_scheduler_handoff_source_review_matches(
      path,
      row
    )
    |> ContactAllocationHandoffContracts.validate_allocation_fields(path, row)
    |> ContactAllocationHandoffContracts.validate_allocation_matches_source(path, row)
    |> ContactAllocationHandoffContracts.validate_scheduler_handoff_source_review_allocation_matches(
      path,
      row
    )
    |> CommandWindowManeuverHandoffContracts.validate_command_window_matches_source(path, row)
    |> CommandWindowManeuverHandoffContracts.validate_scheduler_handoff_source_review_command_window_matches(
      path,
      row
    )
    |> CommandWindowManeuverHandoffContracts.validate_maneuver_review_matches_source(path, row)
    |> CommandWindowManeuverHandoffContracts.validate_scheduler_handoff_source_review_maneuver_review_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_timeline_diff_matches_source(path, row)
    |> TimelineHandoffContracts.validate_scheduler_handoff_source_review_timeline_diff_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_timeline_transition_application_matches_source(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_scheduler_handoff_source_review_timeline_transition_application_matches(
      path,
      row
    )
    |> CandidateHandoffContracts.validate_candidate_rejection_matches_source(path, row)
    |> CandidateHandoffContracts.validate_scheduler_handoff_source_review_candidate_rejection_matches(
      path,
      row
    )
    |> CandidateHandoffContracts.validate_candidate_diff_matches_source(path, row)
    |> CandidateHandoffContracts.validate_scheduler_handoff_source_review_candidate_diff_matches(
      path,
      row
    )
    |> OptimizationHandoffContracts.validate_constraint_matches_source(path, row)
    |> OptimizationHandoffContracts.validate_scheduler_handoff_source_review_constraint_matches(
      path,
      row
    )
    |> OptimizationHandoffContracts.validate_objective_satisfaction_matches_source(path, row)
    |> OptimizationHandoffContracts.validate_scheduler_handoff_source_review_objective_satisfaction_matches(
      path,
      row
    )
    |> OptimizationHandoffContracts.validate_score_term_matches_source(path, row)
    |> OptimizationHandoffContracts.validate_scheduler_handoff_source_review_score_term_matches(
      path,
      row
    )
    |> OptimizationHandoffContracts.validate_objective_tradeoff_matches_source(path, row)
    |> OptimizationHandoffContracts.validate_scheduler_handoff_source_review_objective_tradeoff_matches(
      path,
      row
    )
    |> PolicyPlanHandoffContracts.validate_approval_requirement_matches_source(path, row)
    |> PolicyPlanHandoffContracts.validate_scheduler_handoff_source_review_approval_requirement_matches(
      path,
      row
    )
    |> PolicyPlanHandoffContracts.validate_plan_delta_matches_source(path, row)
    |> PolicyPlanHandoffContracts.validate_scheduler_handoff_source_review_plan_delta_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_warning_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_scheduler_handoff_source_review_timeline_dependency_impact_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_scheduler_handoff_source_review_timeline_publication_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_scheduler_handoff_source_review_timeline_activity_precondition_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_scheduler_handoff_source_review_timeline_lifecycle_state_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_scheduler_handoff_source_review_timeline_preservation_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_timeline_protection_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_policy_escalation_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_freshness_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_refresh_budget_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_schema_validation_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_execution_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_quality_gate_matches(
      path,
      row
    )
    |> SourceReviewHandoffContracts.validate_operational_readiness_matches(
      path,
      row
    )
    |> RiskFeedbackHandoffContracts.validate_risk_explanation_matches_source(path, row)
    |> RiskFeedbackHandoffContracts.validate_scheduler_handoff_source_review_risk_explanation_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_operational_timeline_matches_source(path, row)
    |> TimelineHandoffContracts.validate_scheduler_handoff_source_review_operational_timeline_matches(
      path,
      row
    )
    |> StrategyHandoffContracts.validate_strategy_recommendation_matches_source(path, row)
    |> StrategyHandoffContracts.validate_scheduler_handoff_source_review_strategy_recommendation_matches(
      path,
      row
    )
    |> StrategyHandoffContracts.validate_strategy_tradeoff_matches_source(path, row)
    |> StrategyHandoffContracts.validate_scheduler_handoff_source_review_strategy_tradeoff_matches(
      path,
      row
    )
    |> StrategyHandoffContracts.validate_branch_comparison_matches_source(path, row)
    |> StrategyHandoffContracts.validate_ranking_comparison_matches_source(path, row)
    |> StrategyHandoffContracts.validate_scheduler_handoff_source_review_ranking_comparison_matches(
      path,
      row
    )
    |> StrategyHandoffContracts.validate_pareto_frontier_matches_source(path, row)
    |> StrategyHandoffContracts.validate_scheduler_handoff_source_review_pareto_frontier_matches(
      path,
      row
    )
    |> RiskFeedbackHandoffContracts.validate_realized_feedback_matches_source(path, row)
    |> RiskFeedbackHandoffContracts.validate_scheduler_handoff_source_review_realized_feedback_matches(
      path,
      row
    )
    |> ContactReviewHandoffContracts.validate_provider_counteroffer_matches_source(path, row)
    |> ContactReviewHandoffContracts.validate_scheduler_handoff_source_review_provider_counteroffer_matches(
      path,
      row
    )
    |> ContactReviewHandoffContracts.validate_contact_intent_matches_source(path, row)
    |> ContactReviewHandoffContracts.validate_scheduler_handoff_source_review_contact_intent_matches(
      path,
      row
    )
    |> StationCalendarHandoffContracts.validate_matches_source(path, row)
    |> StationCalendarHandoffContracts.validate_scheduler_handoff_source_review_matches(
      path,
      row
    )
    |> ContactAllocationHandoffContracts.validate_provider_calendar_contention_matches_source(
      path,
      row
    )
    |> ContactAllocationHandoffContracts.validate_scheduler_handoff_source_review_provider_calendar_contention_matches(
      path,
      row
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
    |> ContactAllocationHandoffContracts.validate_scheduler_handoff_source_review_capacity_pack_matches(
      path,
      row
    )
    |> TimelineHandoffContracts.validate_timeline_publication_matches_source_summary(path, row)
    |> TransitionApplicationChecks.validate_selected_timeline_integrity_fields(path, row)
    |> validate_timeline_source_fields(path, row)
  end

  defp validate_source_window_context_fields(issues, path, row) do
    issues
    |> expect_optional_type(path, row, "source_window_id", :binary)
    |> expect_optional_type(path, row, "source_window_type", :binary)
    |> Orbital.Resources.SourceWindowLineage.Checks.validate_optional_source_window(
      path,
      row,
      "source_window"
    )
    |> expect_optional_type(
      path,
      row,
      "first_resource_pressure_source_window_id",
      :binary
    )
    |> expect_optional_type(
      path,
      row,
      "first_resource_pressure_source_window_type",
      :binary
    )
    |> Orbital.Resources.SourceWindowLineage.Checks.validate_optional_source_window(
      path,
      row,
      "first_resource_pressure_source_window"
    )
    |> StableIdValidation.validate_nested_id_match(
      path,
      row,
      "first_resource_pressure_source_window",
      "id",
      "first_resource_pressure_source_window_id",
      "must match first_resource_pressure_source_window_id"
    )
    |> Orbital.Resources.SourceWindowLineage.Checks.validate_optional_source_window_lineage(
      path,
      row,
      "source_window_lineage"
    )
    |> expect_optional_type(path, row, "replacement_candidate_id", :binary)
    |> expect_optional_type(
      path,
      row,
      "replacement_source_window_id",
      :binary
    )
    |> expect_optional_type(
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
  end

  defp validate_activity_and_timeline_context_fields(issues, path, row) do
    issues
    |> expect_optional_type(path, row, "source_review_row", :map)
    |> expect_optional_type(path, row, "import_activity_context", :map)
    |> expect_optional_type(path, row, "source_activity_context", :map)
    |> expect_optional_type(path, row, "realized_activity_context", :map)
    |> expect_optional_type(
      path,
      row,
      "replacement_activity_context",
      :map
    )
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
    |> expect_optional_type(path, row, "timeline_link", :map)
    |> TimelineContextValidation.validate_optional_timeline_link(path, row, "timeline_link")
    |> expect_optional_type(path, row, "source_timeline_identity", :map)
    |> expect_optional_type(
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
    |> expect_optional_type(path, row, "import_side", :binary)
  end

  defp validate_timeline_source_fields(issues, path, row) do
    issues
    |> expect_optional_type(path, row, "source_timeline_diff_summary", :map)
    |> expect_optional_type(
      path,
      row,
      "source_timeline_transition_application_summary",
      :map
    )
    |> expect_optional_type(path, row, "source_timeline_application", :map)
    |> expect_optional_type(path, row, "source_timeline_integrity", :map)
    |> expect_optional_type(path, row, "source_timeline_protection", :map)
    |> expect_optional_type(path, row, "source_timeline_activity_state", :map)
    |> expect_optional_type(
      path,
      row,
      "source_timeline_lifecycle_state",
      :map
    )
    |> expect_optional_type(
      path,
      row,
      "source_timeline_activity_precondition_summary",
      :map
    )
    |> expect_optional_type(path, row, "source_timeline_preservation", :map)
    |> expect_optional_type(
      path,
      row,
      "source_timeline_dependency_impact",
      :map
    )
    |> expect_optional_type(
      path,
      row,
      "source_timeline_publication_summary",
      :map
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
    |> TimelineContextValidation.validate_optional_timeline_protection_summary(
      path,
      row,
      "source_timeline_protection"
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
    |> TimelineSourceValidation.validate_optional_timeline_preservation_source_row(
      path <> ".source_timeline_preservation",
      Map.get(row, "source_timeline_preservation")
    )
    |> TimelineSourceValidation.validate_optional_timeline_dependency_impact_source_row(
      path <> ".source_timeline_dependency_impact",
      Map.get(row, "source_timeline_dependency_impact")
    )
    |> TimelineHandoffContracts.validate_optional_timeline_publication_summary_source(
      path <> ".source_timeline_publication_summary",
      Map.get(row, "source_timeline_publication_summary")
    )
  end

  defp validate_station_calendar_fields(issues, path, row) do
    issues
    |> expect_optional_type(path, row, "station_calendar_directions", :list)
    |> validate_string_list_items(path, row, "station_calendar_directions")
    |> expect_optional_type(path, row, "station_calendar_status", :binary)
    |> expect_optional_integer(
      path,
      row,
      "station_calendar_overlap_count"
    )
    |> expect_optional_type(
      path,
      row,
      "station_calendar_overlap_entry_ids",
      :list
    )
    |> validate_optional_stable_id_list(
      path,
      row,
      "station_calendar_overlap_entry_ids"
    )
    |> expect_optional_type(
      path,
      row,
      "station_calendar_overlap_availabilities",
      :list
    )
    |> validate_string_list_items(
      path,
      row,
      "station_calendar_overlap_availabilities"
    )
    |> expect_optional_type(
      path,
      row,
      "station_calendar_entry_ambiguous",
      :boolean
    )
    |> expect_optional_integer(
      path,
      row,
      "station_calendar_ambiguous_entry_count"
    )
    |> expect_field_at_least(
      path,
      row,
      "station_calendar_ambiguous_entry_count",
      0
    )
    |> expect_optional_type(
      path,
      row,
      "station_calendar_ambiguous_entry_ids",
      :list
    )
    |> validate_optional_stable_id_list(
      path,
      row,
      "station_calendar_ambiguous_entry_ids"
    )
    |> expect_optional_integer(
      path,
      row,
      "station_calendar_reservation_overlap_count"
    )
    |> expect_optional_type(
      path,
      row,
      "station_calendar_reservation_ids",
      :list
    )
    |> validate_optional_stable_id_list(
      path,
      row,
      "station_calendar_reservation_ids"
    )
    |> expect_optional_type(path, row, "station_calendar_reserved_by", :list)
    |> validate_string_list_items(
      path,
      row,
      "station_calendar_reserved_by"
    )
    |> expect_optional_type(
      path,
      row,
      "station_calendar_reservation_statuses",
      :list
    )
    |> validate_string_list_items(
      path,
      row,
      "station_calendar_reservation_statuses"
    )
    |> expect_optional_type(
      path,
      row,
      "station_calendar_reservation_expires_at_s",
      :list
    )
    |> validate_number_list_items(
      path,
      row,
      "station_calendar_reservation_expires_at_s"
    )
    |> expect_optional_type(
      path,
      row,
      "station_calendar_trust_boundary_status",
      :binary
    )
    |> expect_optional_type(path, row, "trust_boundary", :binary)
  end

  defp validate_target_and_candidate_diff_fields(issues, path, row) do
    issues
    |> expect_optional_type(path, row, "source_target", :map)
    |> expect_optional_number(path, row, "target_latitude_deg")
    |> expect_optional_number(path, row, "target_longitude_deg")
    |> expect_optional_number(path, row, "target_minimum_elevation_deg")
    |> expect_optional_number(path, row, "target_priority")
    |> expect_optional_type(path, row, "target_priority_source", :binary)
    |> expect_optional_type(
      path,
      row,
      "target_priority_objective_ids",
      :list
    )
    |> validate_optional_stable_id_list(
      path,
      row,
      "target_priority_objective_ids"
    )
    |> expect_optional_type(
      path,
      row,
      "target_priority_objective_type",
      :binary
    )
    |> ChangeFieldContracts.validate_semantic_change_details(path, row)
    |> ChangeFieldContracts.validate_changed_fields(path, row)
  end
end
