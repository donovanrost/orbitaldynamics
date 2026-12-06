defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDiff.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a timeline diff review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("timeline_diff", "review_timeline_diff", "present", has_import: false) ++
          [
            {"operator_action_reason", {:first, ["operator_action_reason", "reason"]}},
            {"import_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:call, :generic_review_activity_context, [:row]}]}},
            {"source_activity_context",
             {:call, :normalize_provider_result_artifact_fields, ["source_activity_context"]}},
            {"replacement_activity_context",
             {:call, :normalize_provider_result_artifact_fields, ["replacement_activity_context"]}}
          ],
      passthrough: ~w(
        subject_id timeline_id diff_status activity_id activity_type scenario_id
        source_activity_id replacement_activity_id source_activity_type
        replacement_activity_type source_spacecraft_id replacement_spacecraft_id
        source_ground_station_id replacement_ground_station_id source_target_id
        replacement_target_id source_source_window_id replacement_source_window_id
        source_starts_at_s source_ends_at_s replacement_starts_at_s
        replacement_ends_at_s start_delta_s end_delta_s source_status
        replacement_status source_approval_status replacement_approval_status
        source_locked replacement_locked source_protection_decision
        source_protection_category source_protection_reason
        replacement_protection_decision replacement_protection_category
        replacement_protection_reason source_timeline_integrity_status
        source_timeline_integrity_issue_count source_timeline_integrity_issue_types
        source_timeline_integrity_issues source_missing_dependency_activity_ids
        source_missing_dependency_timeline_ids source_self_dependency_activity_ids
        source_self_dependency_timeline_ids source_dependency_cycle_activity_ids
        source_dependency_cycle_timeline_ids replacement_timeline_integrity_status
        replacement_timeline_integrity_issue_count
        replacement_timeline_integrity_issue_types
        replacement_timeline_integrity_issues
        replacement_missing_dependency_activity_ids
        replacement_missing_dependency_timeline_ids
        replacement_self_dependency_activity_ids
        replacement_self_dependency_timeline_ids
        replacement_dependency_cycle_activity_ids
        replacement_dependency_cycle_timeline_ids status_transition
        approval_transition changed_fields timeline_identity_collision
        duplicate_timeline_identity_scope source_duplicate_activity_count
        replacement_duplicate_activity_count source_duplicate_activity_ids
        replacement_duplicate_activity_ids source_duplicate_activities
        replacement_duplicate_activities source_invalid_activity_input
        source_invalid_activity_input_reason source_activity
        replacement_invalid_activity_input replacement_invalid_activity_input_reason
        replacement_activity transition_decision transition_decision_reason
        requires_operator_review application_status selected_activity_source
        selected_activity selected_timeline_integrity_status
        selected_timeline_integrity_issue_count
        selected_timeline_integrity_issue_types selected_timeline_integrity_issues
        selected_missing_dependency_activity_ids
        selected_missing_dependency_timeline_ids selected_self_dependency_activity_ids
        selected_self_dependency_timeline_ids
        selected_duplicate_dependency_activity_ids
        selected_duplicate_dependency_timeline_ids
        selected_duplicate_exclusivity_activity_ids
        selected_duplicate_exclusivity_timeline_ids
        selected_dependency_cycle_activity_ids selected_dependency_cycle_timeline_ids
        selected_dependency_order_violation_activity_ids
        selected_dependency_order_violation_timeline_ids
        selected_exclusivity_violation_activity_ids
        selected_exclusivity_violation_timeline_ids
        selected_exclusivity_violation_group policy_classification
        approval_rule_matches source_policy_decision required_operator_action reason
        timeline_link source_timeline_identity replacement_timeline_identity
        source_timeline_diff source_timeline_diff_summary
        source_timeline_diff_summary_source_activity_count
        source_timeline_diff_summary_replacement_activity_count
        source_timeline_diff_summary_row_count
        source_timeline_diff_summary_added_count
        source_timeline_diff_summary_removed_count
        source_timeline_diff_summary_changed_count
        source_timeline_diff_summary_unchanged_count
        source_timeline_diff_summary_review_required_count
        source_timeline_diff_summary_duplicate_timeline_identity_count
        source_timeline_diff_summary_invalid_source_activity_input_count
        source_timeline_diff_summary_invalid_replacement_activity_input_count
        source_timeline_diff_summary_diff_status_counts
        source_timeline_diff_summary_transition_decision_counts
        source_timeline_diff_summary_required_operator_action_counts
        source_timeline_diff_summary_changed_field_counts
        source_timeline_diff_summary_status_transition_category_counts
        source_timeline_diff_summary_approval_transition_category_counts
        source_timeline_diff_summary_added_timeline_ids
        source_timeline_diff_summary_removed_timeline_ids
        source_timeline_diff_summary_changed_timeline_ids
        source_timeline_diff_summary_unchanged_timeline_ids
        source_timeline_diff_summary_duplicate_timeline_identity_ids
        source_timeline_diff_summary_invalid_source_activity_input_ids
        source_timeline_diff_summary_invalid_replacement_activity_input_ids
        source_timeline_diff_summary_review_timeline_ids
        source_timeline_diff_summary_review_timeline_ids_by_required_operator_action
        source_timeline_diff_summary_review_timeline_ids_by_status_transition_category
        source_timeline_diff_summary_review_timeline_ids_by_approval_transition_catego
        ry source_timeline_diff_summary_timeline_ids_by_changed_field
        transition_application_provenance source_timeline_application
        source_timeline_transition_application_summary
        source_transition_application_source_activity_count
        source_transition_application_replacement_activity_count
        source_transition_application_count
        source_transition_application_selected_activity_count
        source_transition_application_review_required_count
        source_transition_application_preserved_source_count
        source_transition_application_recorded_replacement_count
        source_transition_application_withheld_review_count
        source_transition_application_selected_timeline_integrity_review_count
        source_transition_application_selected_timeline_integrity_issue_count
        source_transition_application_selected_timeline_integrity_issue_types
        source_transition_application_status_counts
        source_transition_application_decision_counts
        source_transition_application_required_operator_action_counts
        source_transition_application_status_transition_category_counts
        source_transition_application_approval_transition_category_counts
        source_transition_application_selected_activity_ids
        source_transition_application_selected_timeline_ids
        source_transition_application_review_activity_ids
        source_transition_application_review_timeline_ids
        source_transition_application_review_timeline_ids_by_required_operator_action 
        source_transition_application_review_timeline_ids_by_status_transition_categor
        y source_transition_application_review_timeline_ids_by_approval_transition_cat
        egory source_transition_application_preserved_source_timeline_ids
        source_transition_application_recorded_replacement_timeline_ids
        source_transition_application_withheld_review_timeline_ids
      )
    }
  end
end
