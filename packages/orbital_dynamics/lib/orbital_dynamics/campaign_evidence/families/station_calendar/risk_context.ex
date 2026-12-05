defmodule OrbitalDynamics.CampaignEvidence.Families.StationCalendar.RiskContext do
  @moduledoc """
  The risk-context declaration of the station_calendar family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "station_calendar_pressure_",
      match: [
        %{"feedback_scope" => "station_calendar"},
        %{
          ["type", "risk_type"] =>
            {:in,
             ["ground_station_reserved", "ground_station_outage", "reduced_downlink_capacity"]}
        }
      ],
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"ground_station_ids", "ground_station_id"},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"capacity_fraction_values", "capacity_fraction"},
        {"station_availabilities", "station_availability"},
        {"station_contention_statuses", "station_contention_status"},
        {"station_calendar_entry_ids", "station_calendar_entry_id"},
        {"station_calendar_provider_ids", "station_calendar_provider_id"},
        {"station_calendar_provider_entry_ids", "station_calendar_provider_entry_id"},
        {"station_calendar_directions", ["station_calendar_directions"]},
        {"station_calendar_statuses", "station_calendar_status"},
        {"station_calendar_overlap_count_values", "station_calendar_overlap_count"},
        {"station_calendar_overlap_entry_ids", ["station_calendar_overlap_entry_ids"]},
        {"station_calendar_overlap_availabilities", ["station_calendar_overlap_availabilities"]},
        {"station_calendar_entry_ambiguous_values", "station_calendar_entry_ambiguous"},
        {"station_calendar_ambiguous_entry_count_values",
         "station_calendar_ambiguous_entry_count"},
        {"station_calendar_ambiguous_entry_ids", ["station_calendar_ambiguous_entry_ids"]},
        {"station_calendar_reservation_overlap_count_values",
         "station_calendar_reservation_overlap_count"},
        {"station_calendar_reservation_ids", ["station_calendar_reservation_ids"]},
        {"station_calendar_reserved_by", ["station_calendar_reserved_by"]},
        {"station_calendar_reservation_statuses", ["station_calendar_reservation_statuses"]},
        {"station_calendar_trust_boundary_statuses", "station_calendar_trust_boundary_status"},
        {"station_reservation_ids", ["station_reservation_id", "reservation_id"]},
        {"station_reserved_by", ["station_reserved_by", "reserved_by"]},
        {"station_reservation_statuses", ["station_reservation_status", "reservation_status"]},
        {"station_reservation_match_statuses", "station_reservation_match_status"},
        {"station_reservation_expires_at_values_s", "station_reservation_expires_at_s"},
        {"station_reservation_expiration_statuses", "station_reservation_expiration_status"},
        {"provider_calendar_contention_group_ids", "provider_calendar_contention_group_id"},
        {"provider_calendar_contention_statuses", "provider_calendar_contention_status"},
        {"provider_calendar_contention_entry_ids", ["provider_calendar_contention_entry_ids"]},
        {"provider_calendar_contention_provider_ids",
         ["provider_calendar_contention_provider_ids"]},
        {"provider_calendar_contention_provider_entry_ids",
         ["provider_calendar_contention_provider_entry_ids"]},
        {"provider_calendar_contention_availabilities",
         ["provider_calendar_contention_availabilities"]},
        {"provider_calendar_contention_directions", ["provider_calendar_contention_directions"]},
        {"provider_calendar_contention_reservation_ids",
         ["provider_calendar_contention_reservation_ids"]},
        {"provider_calendar_contention_reserved_by",
         ["provider_calendar_contention_reserved_by"]},
        {"provider_calendar_contention_reservation_statuses",
         ["provider_calendar_contention_reservation_statuses"]},
        {"provider_calendar_contention_trust_boundary_statuses",
         ["provider_calendar_contention_trust_boundary_statuses"]},
        {"provider_calendar_contention_overlap_pairs",
         ["provider_calendar_contention_overlap_pairs"]},
        {"required_operator_actions", "required_operator_action"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]}
      ]
    }
  end
end
