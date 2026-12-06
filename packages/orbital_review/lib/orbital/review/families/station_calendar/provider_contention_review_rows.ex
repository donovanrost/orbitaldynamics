defmodule Orbital.Review.Families.StationCalendar.ProviderContentionReviewRows do
  @moduledoc """
  The operator review row of the station calendar family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: escalation.
  """

  import Orbital.Review.Families.Support.RowSupport, only: [review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn row, env -> review_id(["station_provider_contention", row["id"], env.index]) end}},
        {"review_type", {:const, "station_calendar_review"}},
        {"source", {:env, :source}},
        {"subject_id", "id"},
        {"action", {:default, "required_operator_action", "review_station_provider_contention"}},
        {"required_operator_action",
         {:default, "required_operator_action", "review_station_provider_contention"}},
        {"approval_status", {:default, "approval_status", "operator_review_required"}},
        {"reason",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.StationCalendar.OperatorPackage.station_provider_contention_reason(
              row
            )
          end}},
        {"source_policy_decision", "policy_decision"},
        {"escalation_level", {:from, :escalation, "escalation_level"}},
        {"escalation_queue", {:from, :escalation, "escalation_queue"}},
        {"escalation_role", {:from, :escalation, "escalation_role"}},
        {"required_authority", {:from, :escalation, "required_authority"}},
        {"sla_s", {:from, :escalation, "sla_s"}},
        {"source_policy_escalation", {:bound, :escalation}},
        {"provider_calendar_contention_group_id", "id"},
        {"provider_calendar_contention_entry_count", "entry_count"},
        {"provider_calendar_contention_entry_ids", "entry_ids"},
        {"provider_calendar_contention_provider_ids", "provider_ids"},
        {"provider_calendar_contention_provider_entry_ids", "provider_entry_ids"},
        {"provider_calendar_contention_availabilities", "availabilities"},
        {"provider_calendar_contention_directions", "directions"},
        {"provider_calendar_contention_reservation_ids", "reservation_ids"},
        {"provider_calendar_contention_reserved_by", "reserved_by"},
        {"provider_calendar_contention_reservation_statuses", "reservation_statuses"},
        {"provider_calendar_contention_reservation_expires_at_s", "reservation_expires_at_s"},
        {"provider_calendar_contention_trust_boundary_statuses", "trust_boundary_statuses"},
        {"provider_calendar_contention_overlap_pairs", "overlap_pairs"},
        {"source_station_calendar_provider_contention", :row}
      ],
      passthrough: ~w(
        ground_station_id starts_at_s ends_at_s overlap_duration_s
        operator_action_reason approval_requirements approval_rule_matches
        provider_calendar_contention_status station_reservation_hold_import_status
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
      )
    }
  end
end
