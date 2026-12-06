defmodule OrbitalDynamics.CampaignEvidence.Families.CommandWindow.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a command window review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("command_window", "review_command_window", "not_applicable") ++
          [
            {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
            {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
            {"scheduler_handoff_type",
             {:first, ["scheduler_handoff_type", {:const, "command_window"}]}},
            {"import_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:first, ["source_activity_context", "activity_context"]}]}},
            {"source_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:first, ["source_activity_context", "activity_context"]}]}}
          ],
      passthrough: ~w(
        subject_id branch_id activity_id activity_type timeline_id scenario_id
        window_type direction ground_station_id starts_at_s ends_at_s status locked
        contact_success command_success command_success_factor
        command_success_factor_source station_availability capacity_fraction
        station_contention_status station_calendar_entry_id
        station_calendar_provider_id station_calendar_provider_entry_id
        station_calendar_directions station_calendar_status
        station_calendar_trust_boundary_status trust_boundary provenance
        source_station_calendar_entry source_station_calendar_overlaps
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s station_reservation_id
        station_reservation_expires_at_s station_reserved_by
        station_reservation_status station_reservation_match_status
        required_operator_action operator_action_reason
        superseded_required_operator_action superseded_operator_action_reason
        timeline_integrity_status timeline_integrity_issue_count
        timeline_integrity_issue_types timeline_integrity_issues
        missing_dependency_activity_ids missing_dependency_timeline_ids
        self_dependency_activity_ids self_dependency_timeline_ids
        dependency_cycle_activity_ids dependency_cycle_timeline_ids
        dependency_order_violation_activity_ids
        dependency_order_violation_timeline_ids exclusivity_violation_activity_ids
        exclusivity_violation_timeline_ids exclusivity_violation_group
        execution_boundary requirement_type required_authority policy_bundle_id
        rule_id escalation_level escalation_queue escalation_role sla_s
        approval_requirements approval_rule_matches source_policy_decision
        source_policy_escalation dependency_activity_ids dependency_timeline_ids
        exclusive_with_activity_ids exclusive_with_timeline_ids has_source_window
        has_scheduler_handoff source_window_id source_window_type timeline_identity
        invalid_activity_input invalid_activity_input_reason source_activity
        source_command_window
      )
    }
  end
end
