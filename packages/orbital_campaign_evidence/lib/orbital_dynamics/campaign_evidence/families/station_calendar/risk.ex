defmodule OrbitalDynamics.CampaignEvidence.Families.StationCalendar.Risk do
  @moduledoc """
  The risk of a station_calendar provenance summary: affected-contact, provider-contention or station-availability pressure.
  """

  @copied ~w(
    affected_contact_availability_counts affected_contact_count
    affected_contact_ground_station_counts affected_contact_ids
    affected_station_calendar_entry_ids affected_station_reservation_ids
    branch_local_affected_contact_pressure branch_local_provider_contention_pressure
    branch_local_station_availability_pressure contact_ids_by_availability
    contact_ids_by_direction contact_ids_by_ground_station contact_ids_by_reserved_by
    contact_ids_by_status direction_counts direction_routing
    earliest_station_reservation_expires_at_s minimum_station_capacity_fraction
    provider_calendar_contention_capacity_fractions
    provider_calendar_contention_capacity_fractions_by_direction
    provider_calendar_contention_capacity_fractions_by_ground_station
    provider_calendar_contention_capacity_fractions_by_provider
    provider_calendar_contention_direction_counts
    provider_calendar_contention_ground_station_counts
    provider_calendar_contention_group_count provider_calendar_contention_group_ids
    provider_calendar_contention_group_ids_by_direction
    provider_calendar_contention_minimum_capacity_fraction
    provider_calendar_contention_provider_counts
    provider_calendar_contention_provider_entry_ids
    provider_calendar_contention_provider_entry_ids_by_direction
    provider_calendar_contention_source_entry_ids
    provider_calendar_contention_source_entry_ids_by_direction reserved_by_counts
    source_report_count source_report_paths source_report_row_count
    station_calendar_entry_ids_by_availability station_calendar_entry_ids_by_direction
    station_calendar_entry_ids_by_ground_station
    station_calendar_entry_ids_by_reserved_by station_calendar_entry_ids_by_status
    station_calendar_status_counts station_capacity_fractions
    station_capacity_fractions_by_availability station_capacity_fractions_by_direction
    station_capacity_fractions_by_ground_station station_capacity_fractions_by_status
    station_reservation_expires_at_s station_reservation_ids_by_availability
    station_reservation_ids_by_direction station_reservation_ids_by_ground_station
    station_reservation_ids_by_reserved_by station_reservation_ids_by_status
    trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [{true, "branch_local_station_calendar_pressure"}],
        [
          {true, "branch_local_affected_contact_pressure"},
          {true, "branch_local_provider_contention_pressure"},
          {true, "branch_local_station_availability_pressure"}
        ]
      ],
      suppressed_by: {:ref, :station_calendar},
      rows: [
        %{
          name: :station_calendar,
          copy: @copied,
          keys: %{
            "affected_contact_availabilities" => "affected_contact_availability_counts",
            "station_calendar_statuses" => "station_calendar_status_counts"
          },
          fields: %{
            "directions" =>
              {:union,
               [
                 {:keys, "direction_counts"},
                 {:keys, "provider_calendar_contention_direction_counts"}
               ]},
            "feedback_scope" => {:const, "station_calendar"},
            "feedback_source" => {:const, "candidate_source.station_calendar_replay_summary"},
            "ground_station_ids" =>
              {:union,
               [
                 {:keys, "affected_contact_ground_station_counts"},
                 {:keys, "provider_calendar_contention_ground_station_counts"}
               ]},
            "reason" =>
              {:const,
               "candidate source station-calendar replay reports affected-contact, provider-contention, or station-availability pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "station_calendar_pressure"}
          }
        }
      ]
    }
  end
end
