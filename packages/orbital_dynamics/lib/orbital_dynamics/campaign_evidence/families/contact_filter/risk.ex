defmodule OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Risk do
  @moduledoc """
  The risk of a contact_filter provenance summary: suppressed candidates, invalid contact inputs or station suppression.
  """

  @copied ~w(
    branch_local_candidate_suppression_pressure
    branch_local_invalid_contact_input_pressure
    branch_local_station_suppression_pressure contact_ids_by_direction
    contact_ids_by_suppressed_reason direction_counts direction_routing
    invalid_contact_input_count invalid_contact_input_ids source_report_count
    source_report_paths source_report_row_count station_suppression_availability_counts
    station_suppression_contact_ids_by_availability
    station_suppression_contact_ids_by_ground_station
    station_suppression_contact_ids_by_status station_suppression_count
    station_suppression_ground_station_counts
    station_suppression_station_calendar_entry_ids_by_availability
    station_suppression_station_calendar_entry_ids_by_ground_station
    station_suppression_station_calendar_entry_ids_by_status
    station_suppression_station_calendar_provider_entry_ids_by_availability
    station_suppression_station_calendar_provider_entry_ids_by_ground_station
    station_suppression_station_calendar_provider_entry_ids_by_status
    station_suppression_station_reservation_ids_by_availability
    station_suppression_station_reservation_ids_by_ground_station
    station_suppression_station_reservation_ids_by_status
    station_suppression_status_counts suppressed_candidate_count
    suppressed_reason_counts trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [{true, "branch_local_contact_filter_pressure"}],
        [
          {true, "branch_local_candidate_suppression_pressure"},
          {true, "branch_local_invalid_contact_input_pressure"},
          {true, "branch_local_station_suppression_pressure"}
        ]
      ],
      suppressed_by: {:ref, :contact_filter},
      rows: [
        %{
          name: :contact_filter,
          copy: @copied,
          keys: %{
            "ground_station_ids" => "station_suppression_ground_station_counts",
            "station_availabilities" => "station_suppression_availability_counts"
          },
          fields: %{
            "directions" => {:union, [{:keys, "direction_counts"}, {:copy, "directions"}]},
            "feedback_scope" => {:const, "contact_filter"},
            "feedback_source" => {:const, "candidate_source.contact_filter_replay_summary"},
            "reason" =>
              {:const,
               "candidate source contact-filter replay reports suppressed candidates, invalid contact inputs, or station suppression"},
            "severity" => {:const, "medium"},
            "type" => {:const, "downlink_completion_gap"}
          }
        }
      ]
    }
  end
end
