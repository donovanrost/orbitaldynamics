defmodule Orbital.Timeline.Feedback.ReconciliationPlanEvidence do
  @moduledoc false
  require Orbital.Activity.Timeline.Sparse, as: Sparse

  def append(pairs, planned) do
    Sparse.pairs(
      %{
        "dependency_activity_ids" => value(planned, "dependency_activity_ids"),
        "dependency_timeline_ids" => value(planned, "dependency_timeline_ids"),
        "exclusive_with_activity_ids" => value(planned, "exclusive_with_activity_ids"),
        "exclusive_with_timeline_ids" => value(planned, "exclusive_with_timeline_ids"),
        "scheduler_handoff_status" => value(planned, "scheduler_handoff_status"),
        "scheduler_handoff_type" => value(planned, "scheduler_handoff_type"),
        "scheduler_handoff_id" => value(planned, "scheduler_handoff_id"),
        "scheduler_handoff_contract" => value(planned, "scheduler_handoff_contract"),
        "has_scheduler_handoff" => value(planned, "has_scheduler_handoff"),
        "planned_operator_action" => value(planned, "required_operator_action"),
        "planned_operator_action_reason" => value(planned, "operator_action_reason"),
        "superseded_planned_operator_action" =>
          value(planned, "superseded_required_operator_action"),
        "superseded_planned_operator_action_reason" =>
          value(planned, "superseded_operator_action_reason"),
        "timeline_integrity_status" => value(planned, "timeline_integrity_status"),
        "timeline_integrity_issue_count" => value(planned, "timeline_integrity_issue_count"),
        "timeline_integrity_issue_types" => value(planned, "timeline_integrity_issue_types"),
        "timeline_integrity_issues" => value(planned, "timeline_integrity_issues"),
        "invalid_activity_input" => value(planned, "invalid_activity_input"),
        "invalid_activity_input_reason" => value(planned, "invalid_activity_input_reason"),
        "missing_dependency_activity_ids" => value(planned, "missing_dependency_activity_ids"),
        "missing_dependency_timeline_ids" => value(planned, "missing_dependency_timeline_ids"),
        "dependency_cycle_activity_ids" => value(planned, "dependency_cycle_activity_ids"),
        "dependency_cycle_timeline_ids" => value(planned, "dependency_cycle_timeline_ids"),
        "dependency_order_violation_activity_ids" =>
          value(planned, "dependency_order_violation_activity_ids"),
        "dependency_order_violation_timeline_ids" =>
          value(planned, "dependency_order_violation_timeline_ids"),
        "exclusivity_violation_activity_ids" =>
          value(planned, "exclusivity_violation_activity_ids"),
        "exclusivity_violation_timeline_ids" =>
          value(planned, "exclusivity_violation_timeline_ids"),
        "exclusivity_violation_group" => value(planned, "exclusivity_violation_group")
      },
      pairs
    )
  end

  defp value(map, key) do
    case map do
      %{^key => value} -> value
      _ -> nil
    end
  end
end
