defmodule OrbitalDynamics.CampaignEvidence.Families.StationCalendar.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a station calendar review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("station_calendar", "review_station_calendar", nil, has_import: false) ++
          [
            {"import_status",
             {:call, :adapter_import_status,
              [{:const, "present"}, {:default, "approval_status", "operator_review_required"}]}},
            {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
            {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
            {"scheduler_handoff_status", {:const, "not_applicable"}}
          ],
      passthrough: ~w(
        branch_id subject_id contact_id scenario_id activity_type direction
        ground_station_id starts_at_s ends_at_s contact_success contact_success_factor
        contact_success_factor_source command_success command_success_factor
        command_success_factor_source station_calendar_entry_id
        station_calendar_provider_id station_calendar_provider_entry_id
        station_calendar_directions station_calendar_overlap_count
        station_calendar_overlap_entry_ids station_calendar_overlap_availabilities
        station_calendar_entry_ambiguous station_calendar_ambiguous_entry_count
        station_calendar_ambiguous_entry_ids
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s provider_counteroffer_id
        provider_counteroffer_status provider_counteroffer_negotiation_state
        provider_counteroffer_reason_code provider_counteroffer_cost_delta
        provider_counteroffer_lock_deadline_s provider_counteroffer_starts_at_s
        provider_counteroffer_ends_at_s provider_counteroffer_start_delta_s
        provider_counteroffer_end_delta_s provider_counteroffer_duration_delta_s
        station_calendar_trust_boundary_status invalid_feedback_confidence
        invalid_feedback_confidence_reason source_contact_candidate trust_boundary
        status station_availability capacity_fraction station_contention_status
        station_reservation_id station_reservation_expires_at_s station_reserved_by
        station_reservation_status station_reservation_match_status
        station_reservation_hold_import_status
        station_reservation_hold_import_readiness_summary_model
        station_reservation_hold_import_readiness_source
        station_reservation_hold_import_readiness_source_artifact_type
        station_reservation_hold_import_readiness_status
        station_reservation_hold_import_classification station_reservation_hold_count
        station_reservation_hold_ids station_reservation_hold_ids_by_import_status
        station_reservation_hold_ids_by_required_import_action
        station_reservation_hold_ids_by_direction
        station_reservation_hold_ids_by_direction_and_ground_station_id
        station_reservation_hold_contact_ids_by_import_status
        station_reservation_hold_contact_ids_by_expiration_status
        station_reservation_hold_contact_ids_by_direction
        station_reservation_hold_contact_ids_by_direction_and_ground_station_id
        station_reservation_hold_import_status_counts
        station_reservation_hold_required_import_action_counts
        station_reservation_hold_import_execution_boundary
        station_reservation_hold_provider_write station_reservation_hold_scheduler_write
        station_reservation_hold_reservation_acceptance
        source_station_reservation_hold_import_readiness_summary
        provider_calendar_contention_status provider_calendar_contention_group_id
        provider_calendar_contention_entry_count
        provider_calendar_contention_entry_ids
        provider_calendar_contention_provider_ids
        provider_calendar_contention_provider_entry_ids
        provider_calendar_contention_availabilities
        provider_calendar_contention_directions
        provider_calendar_contention_reservation_ids
        provider_calendar_contention_reserved_by
        provider_calendar_contention_reservation_statuses
        provider_calendar_contention_reservation_expires_at_s
        provider_calendar_contention_trust_boundary_statuses
        provider_calendar_contention_overlap_pairs base_station_calendar_row_id
        duplicate_station_calendar_row_id_collision
        duplicate_station_calendar_row_index duplicate_station_calendar_row_count
        required_operator_action operator_action_reason approval_requirements
        approval_rule_matches escalation_level escalation_queue escalation_role
        required_authority sla_s source_policy_escalation source_policy_decision
        source_station_calendar_entry source_station_calendar_overlaps
        source_station_calendar_provider_contention source_station_calendar_review
      )
    }
  end
end
