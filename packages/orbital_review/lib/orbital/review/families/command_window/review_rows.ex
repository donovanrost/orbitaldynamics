defmodule Orbital.Review.Families.CommandWindow.ReviewRows do
  @moduledoc """
  The operator review row of the command window family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: requirement, rule_match, policy_decision, policy_escalation.
  """

  import Orbital.Review.Families.Support.RowSupport, only: [non_empty_map: 1, review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn row, env -> review_id(["command_window", row["activity_id"], env.index]) end}},
        {"review_type", {:const, "command_window_review"}},
        {"source", {:env, :source}},
        {"subject_id", "activity_id"},
        {"approval_status",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.CommandWindow.OperatorPackage.operational_timeline_approval_status(
              row
            )
          end}},
        {"source_approval_status", "approval_status"},
        {"contact_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.CommandWindow.OperatorPackage.provider_result_artifact_value(
              row["contact_result"]
            )
          end}},
        {"command_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.CommandWindow.OperatorPackage.provider_result_artifact_value(
              row["command_result"]
            )
          end}},
        {"action", "required_operator_action"},
        {"reason",
         {:first, ["operator_action_reason", {:const, "command window requires operator review"}]}},
        {"requirement_type", {:from, :requirement, "requirement_type"}},
        {"required_authority",
         {:first,
          [
            {:from, :requirement, "required_authority"},
            {:from, :rule_match, "required_authority"},
            {:from, :policy_escalation, "required_authority"}
          ]}},
        {"policy_bundle_id",
         {:first,
          [
            {:from, :requirement, "policy_bundle_id"},
            {:from, :policy_decision, "policy_bundle_id"}
          ]}},
        {"rule_id",
         {:first,
          [
            {:from, :requirement, "rule_id"},
            {:from, :rule_match, "rule_id"},
            {:from, :policy_escalation, "rule_id"}
          ]}},
        {"escalation_level",
         {:first,
          [
            {:from, :rule_match, "escalation_level"},
            {:from, :policy_escalation, "escalation_level"}
          ]}},
        {"escalation_queue",
         {:first,
          [
            {:from, :rule_match, "escalation_queue"},
            {:from, :policy_escalation, "escalation_queue"}
          ]}},
        {"escalation_role",
         {:first,
          [
            {:from, :rule_match, "escalation_role"},
            {:from, :policy_escalation, "escalation_role"}
          ]}},
        {"sla_s",
         {:first, [{:from, :rule_match, "sla_s"}, {:from, :policy_escalation, "sla_s"}]}},
        {"source_policy_decision", "policy_decision"},
        {"source_policy_escalation",
         {:env_fun, fn _row, env -> non_empty_map(env.bound.policy_escalation) end}},
        {"source_activity_context",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.CommandWindow.OperatorPackage.normalize_provider_result_artifact_fields(
              row["activity_context"]
            )
          end}},
        {"source_command_window", :row}
      ],
      passthrough: ~w(
        activity_id timeline_id scenario_id activity_type window_type direction
        ground_station_id starts_at_s ends_at_s status locked contact_success
        command_success command_success_factor command_success_factor_source
        station_availability capacity_fraction station_contention_status
        station_calendar_entry_id station_calendar_provider_id
        station_calendar_provider_entry_id station_calendar_directions
        station_calendar_status station_calendar_trust_boundary_status trust_boundary
        provenance source_station_calendar_entry source_station_calendar_overlaps
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s station_reservation_id
        station_reservation_expires_at_s station_reserved_by station_reservation_status
        station_reservation_match_status required_operator_action operator_action_reason
        superseded_required_operator_action superseded_operator_action_reason
        timeline_integrity_status timeline_integrity_issue_count
        timeline_integrity_issue_types timeline_integrity_issues
        missing_dependency_activity_ids missing_dependency_timeline_ids
        self_dependency_activity_ids self_dependency_timeline_ids
        dependency_cycle_activity_ids dependency_cycle_timeline_ids
        dependency_order_violation_activity_ids dependency_order_violation_timeline_ids
        exclusivity_violation_activity_ids exclusivity_violation_timeline_ids
        exclusivity_violation_group execution_boundary approval_requirements
        approval_rule_matches scheduler_handoff_status scheduler_handoff_type
        dependency_activity_ids dependency_timeline_ids exclusive_with_activity_ids
        exclusive_with_timeline_ids source_window_id source_window_type
        has_source_window has_scheduler_handoff timeline_identity invalid_activity_input
        invalid_activity_input_reason source_activity
      )
    }
  end
end
