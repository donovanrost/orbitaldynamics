defmodule OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Risk do
  @moduledoc """
  The risk of a link capacity replay summary: a downlink completion gap when the summary
  reports shortfall, actual-throughput or capacity-adjusted pressure.
  """

  @copied ~w(
    source_report_count source_report_row_count source_report_paths
    selected_shortfall_row_count actual_shortfall_row_count actual_throughput_row_count
    capacity_adjusted_throughput_row_count capacity_adjusted_throughput_mb_total
    selected_capacity_adjusted_throughput_mb_total unused_capacity_adjusted_throughput_mb_total
    contact_ids_by_ground_station source_window_ids_by_ground_station
    station_calendar_entry_ids_by_ground_station
    station_calendar_provider_entry_ids_by_ground_station selected_contact_ids
    selected_source_window_ids selected_station_calendar_entry_ids
    selected_station_calendar_provider_entry_ids actual_throughput_contact_ids
    actual_throughput_source_window_ids actual_throughput_station_calendar_entry_ids
    actual_throughput_station_calendar_provider_entry_ids downlink_requirement_status_counts
    contact_ids_by_requirement_status source_window_ids_by_requirement_status
    station_calendar_entry_ids_by_requirement_status
    station_calendar_provider_entry_ids_by_requirement_status direction_routing
    branch_local_capacity_adjusted_throughput_pressure
    branch_local_downlink_shortfall_pressure branch_local_actual_throughput_pressure
    trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      suppressed_by: {:ref, :link_capacity},
      gate: [
        [{true, "branch_local_link_capacity_pressure"}],
        [
          {true, "branch_local_downlink_shortfall_pressure"},
          {true, "branch_local_actual_throughput_pressure"},
          {true, "branch_local_capacity_adjusted_throughput_pressure"}
        ]
      ],
      rows: [
        %{
          name: :link_capacity,
          fields:
            Map.merge(Map.new(@copied, &{&1, {:copy, &1}}), %{
              "type" => {:const, "downlink_completion_gap"},
              "severity" => {:const, "medium"},
              "reason" =>
                {:const,
                 "candidate source link-capacity replay reports downlink shortfall, actual-throughput, or capacity-adjusted pressure"},
              "ground_station_ids" => {:keys, "ground_station_counts"},
              "directions" => {:keys_and_list, "direction_counts", "directions"},
              "spacecraft_ids" => {:keys, "spacecraft_counts"},
              "feedback_source" => {:const, "candidate_source.link_capacity_replay_summary"},
              "feedback_scope" => {:const, "link_capacity"}
            })
        }
      ]
    }
  end
end
