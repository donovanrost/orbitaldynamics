defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDiff.ReviewRows do
  @moduledoc """
  The operator review row of the timeline diff family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: none.
  """

  import OrbitalDynamics.OperatorReview.RowSupport, only: [review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn row, env -> review_id(["timeline_diff", row["timeline_id"], env.index]) end}},
        {"review_type", {:const, "timeline_diff_review"}},
        {"source", {:env, :source}},
        {"subject_id", "timeline_id"},
        {"activity_id", {:first, ["replacement_activity_id", "source_activity_id"]}},
        {"activity_type", {:first, ["replacement_activity_type", "source_activity_type"]}},
        {"action", "required_operator_action"},
        {"approval_status", {:const, "operator_review_required"}},
        {"operator_action_reason", {:first, ["operator_action_reason", "reason"]}},
        {"changed_fields", {:default, "changed_fields", []}},
        {"source_timeline_diff", :row}
      ],
      passthrough: ~w(
        timeline_id diff_status source_activity_id replacement_activity_id
        source_activity_type replacement_activity_type source_spacecraft_id
        replacement_spacecraft_id source_ground_station_id replacement_ground_station_id
        source_target_id replacement_target_id source_source_window_id
        replacement_source_window_id required_operator_action reason scenario_id
        source_starts_at_s source_ends_at_s replacement_starts_at_s
        replacement_ends_at_s start_delta_s end_delta_s source_status replacement_status
        source_approval_status replacement_approval_status source_locked
        replacement_locked source_protection_decision source_protection_category
        source_protection_reason replacement_protection_decision
        replacement_protection_category replacement_protection_reason
        source_timeline_integrity_status source_timeline_integrity_issue_count
        source_timeline_integrity_issue_types source_timeline_integrity_issues
        source_missing_dependency_activity_ids source_missing_dependency_timeline_ids
        source_self_dependency_activity_ids source_self_dependency_timeline_ids
        source_dependency_cycle_activity_ids source_dependency_cycle_timeline_ids
        replacement_timeline_integrity_status replacement_timeline_integrity_issue_count
        replacement_timeline_integrity_issue_types replacement_timeline_integrity_issues
        replacement_missing_dependency_activity_ids
        replacement_missing_dependency_timeline_ids
        replacement_self_dependency_activity_ids
        replacement_self_dependency_timeline_ids
        replacement_dependency_cycle_activity_ids
        replacement_dependency_cycle_timeline_ids status_transition approval_transition
        timeline_identity_collision duplicate_timeline_identity_scope
        source_duplicate_activity_count replacement_duplicate_activity_count
        source_duplicate_activity_ids replacement_duplicate_activity_ids
        source_duplicate_activities replacement_duplicate_activities
        source_invalid_activity_input source_invalid_activity_input_reason
        source_activity replacement_invalid_activity_input
        replacement_invalid_activity_input_reason replacement_activity
        transition_decision transition_decision_reason requires_operator_review
        source_timeline_identity replacement_timeline_identity source_activity_context
        replacement_activity_context application_status selected_activity_source
        selected_activity selected_timeline_integrity_status
        selected_timeline_integrity_issue_count selected_timeline_integrity_issue_types
        selected_timeline_integrity_issues selected_missing_dependency_activity_ids
        selected_missing_dependency_timeline_ids selected_self_dependency_activity_ids
        selected_self_dependency_timeline_ids selected_duplicate_dependency_activity_ids
        selected_duplicate_dependency_timeline_ids
        selected_duplicate_exclusivity_activity_ids
        selected_duplicate_exclusivity_timeline_ids
        selected_dependency_cycle_activity_ids selected_dependency_cycle_timeline_ids
        selected_dependency_order_violation_activity_ids
        selected_dependency_order_violation_timeline_ids
        selected_exclusivity_violation_activity_ids
        selected_exclusivity_violation_timeline_ids selected_exclusivity_violation_group
      )
    }
  end
end
