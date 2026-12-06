defmodule Orbital.Review.Families.StationCalendar.ReviewRows do
  @moduledoc """
  The operator review row of the station calendar family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: action, approval_status, reason, escalation.
  """

  import Orbital.Review.Families.Support.RowSupport,
    only: [provider_result_artifact_value: 1, review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn row, env ->
            review_id([
              "station_calendar",
              row["contact_id"],
              row["station_calendar_entry_id"],
              env.index
            ])
          end}},
        {"review_type", {:const, "station_calendar_review"}},
        {"source", {:env, :source}},
        {"subject_id", "contact_id"},
        {"activity_type", "contact_type"},
        {"contact_result",
         {:env_fun, fn row, _env -> provider_result_artifact_value(row["contact_result"]) end}},
        {"command_result",
         {:env_fun, fn row, _env -> provider_result_artifact_value(row["command_result"]) end}},
        {"provider_counteroffer_start_delta_s",
         {:env_fun,
          fn row, _env ->
            row["provider_counteroffer_start_delta_s"] ||
              Orbital.Review.Families.StationCalendar.OperatorPackage.numeric_delta(
                row["provider_counteroffer_starts_at_s"],
                row["starts_at_s"]
              )
          end}},
        {"provider_counteroffer_end_delta_s",
         {:env_fun,
          fn row, _env ->
            row["provider_counteroffer_end_delta_s"] ||
              Orbital.Review.Families.StationCalendar.OperatorPackage.numeric_delta(
                row["provider_counteroffer_ends_at_s"],
                row["ends_at_s"]
              )
          end}},
        {"provider_counteroffer_duration_delta_s",
         {:env_fun,
          fn row, _env ->
            row["provider_counteroffer_duration_delta_s"] ||
              Orbital.Review.Families.StationCalendar.OperatorPackage.provider_counteroffer_duration_delta(
                row
              )
          end}},
        {"action", {:bound, :action}},
        {"required_operator_action", {:bound, :action}},
        {"approval_status", {:bound, :approval_status}},
        {"reason", {:bound, :reason}},
        {"source_policy_decision", "policy_decision"},
        {"escalation_level", {:from, :escalation, "escalation_level"}},
        {"escalation_queue", {:from, :escalation, "escalation_queue"}},
        {"escalation_role", {:from, :escalation, "escalation_role"}},
        {"required_authority", {:from, :escalation, "required_authority"}},
        {"sla_s", {:from, :escalation, "sla_s"}},
        {"source_policy_escalation", {:bound, :escalation}},
        {"source_station_calendar_review", :row}
      ],
      passthrough: ~w(
        contact_id scenario_id direction ground_station_id starts_at_s ends_at_s
        contact_success contact_success_factor contact_success_factor_source
        command_success command_success_factor command_success_factor_source
        station_calendar_entry_id station_calendar_provider_id
        station_calendar_provider_entry_id station_calendar_directions
        station_calendar_overlap_count station_calendar_overlap_entry_ids
        station_calendar_overlap_availabilities station_calendar_entry_ambiguous
        station_calendar_ambiguous_entry_count station_calendar_ambiguous_entry_ids
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s provider_counteroffer_id
        provider_counteroffer_status provider_counteroffer_negotiation_state
        provider_counteroffer_reason_code provider_counteroffer_cost_delta
        provider_counteroffer_lock_deadline_s provider_counteroffer_starts_at_s
        provider_counteroffer_ends_at_s station_calendar_trust_boundary_status
        trust_boundary status station_availability capacity_fraction
        station_contention_status station_reservation_id
        station_reservation_expires_at_s station_reserved_by station_reservation_status
        station_reservation_match_status station_reservation_hold_import_status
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
        base_station_calendar_row_id duplicate_station_calendar_row_id_collision
        duplicate_station_calendar_row_index duplicate_station_calendar_row_count
        invalid_feedback_confidence invalid_feedback_confidence_reason
        source_contact_candidate operator_action_reason approval_requirements
        approval_rule_matches source_station_calendar_entry
        source_station_calendar_overlaps
      )
    }
  end
end
