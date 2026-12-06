defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.Summary do
  @moduledoc """
  The summary declaration of the `resource_projection_report.v2` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report.
  """

  alias __MODULE__.Report

  # Pressure ids grouped by key, merged across reports:
  # {summary field, row key, row ids, ids mode}. Each report that gives no pairs
  # falls back to the map it records under the summary field.
  @pressure_routes [
    {"resource_pressure_activity_ids_by_status", &Report.pressure_status/1,
     &Report.source_activity_ids/1, :activity},
    {"resource_pressure_activity_ids_by_type", &Report.pressure_types/1,
     &Report.source_activity_ids/1, :activity},
    {"resource_pressure_activity_ids_by_ground_station", &Report.station_id/1,
     &Report.source_activity_ids/1, :activity},
    {"resource_pressure_activity_ids_by_spacecraft", &Report.spacecraft_id/1,
     &Report.source_activity_ids/1, :activity},
    {"resource_pressure_ground_station_ids_by_type", &Report.pressure_types/1,
     &Report.ground_station_ids/1, :row},
    {"resource_pressure_source_window_ids_by_status", &Report.pressure_status/1,
     &Report.source_window_ids/1, :row},
    {"resource_pressure_source_window_ids_by_type", &Report.pressure_types/1,
     &Report.source_window_ids/1, :row},
    {"resource_pressure_station_calendar_entry_ids_by_status", &Report.pressure_status/1,
     &Report.station_calendar_entry_ids/1, :row},
    {"resource_pressure_station_calendar_entry_ids_by_type", &Report.pressure_types/1,
     &Report.station_calendar_entry_ids/1, :row},
    {"resource_pressure_station_calendar_provider_ids_by_status", &Report.pressure_status/1,
     &Report.station_calendar_provider_ids/1, :row},
    {"resource_pressure_station_calendar_provider_ids_by_type", &Report.pressure_types/1,
     &Report.station_calendar_provider_ids/1, :row},
    {"resource_pressure_station_calendar_provider_entry_ids_by_status", &Report.pressure_status/1,
     &Report.station_calendar_provider_entry_ids/1, :row},
    {"resource_pressure_station_calendar_provider_entry_ids_by_type", &Report.pressure_types/1,
     &Report.station_calendar_provider_entry_ids/1, :row}
  ]

  @pressure_counts [
    {"resource_pressure_status_counts", &Report.pressure_status_counts/1},
    {"ground_station_counts", &Report.ground_station_counts/1},
    {"resource_projection_spacecraft_counts", &Report.spacecraft_counts/1},
    {"resource_pressure_type_counts", &Report.pressure_type_counts/1},
    {"resource_pressure_activity_id_counts", &Report.activity_id_counts/1}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "resource_projection_report.v2"},
        trust: %{row: [], report: [{:fun, &Report.trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"projected_resource_count", :sum_count, &Report.projected_resource_count/1},
           {"source_artifact_type_counts", :count_maps, {:token, "source_artifact_type"}},
           {"source_flow_summary_model_counts", :count_maps,
            {:token, "source_flow_summary_model"}},
           {"invalid_activity_input_count", :sum_count,
            &Report.invalid_input_count(&1, :activity)},
           {"invalid_resource_summary_input_count", :sum_count,
            &Report.invalid_input_count(&1, :resource_summary)},
           {"invalid_activity_input_ids", :strings, &Report.invalid_input_ids(&1, :activity)},
           {"invalid_resource_summary_input_ids", :strings,
            &Report.invalid_input_ids(&1, :resource_summary)},
           {"resource_pressure_direction_counts", :count_maps, &Report.direction_counts/1},
           {"resource_pressure_activity_ids_by_direction", :string_lists,
            &Report.activity_ids_by_direction/1}
         ] ++
           for(
             {field, key_fun, ids_fun, ids_mode} <- @pressure_routes,
             do: {field, :string_lists, &Report.route_ids(&1, key_fun, ids_fun, ids_mode, field)}
           ) ++ for({field, fun} <- @pressure_counts, do: {field, :count_maps, fun})},
        {:routes, "resource_pressure_direction_routing",
         [
           {"pressure_count", "resource_pressure_direction_counts", nil},
           {"activity_ids", {:sorted, "resource_pressure_activity_ids_by_direction"}, []}
         ], directions: "resource_pressure_directions"}
      ]
    }
  end
end
