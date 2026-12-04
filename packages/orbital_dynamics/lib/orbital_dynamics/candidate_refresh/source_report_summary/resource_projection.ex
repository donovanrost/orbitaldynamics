defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ResourceProjection do
  @moduledoc false
  # Summarizes the `resource_projection_report.v1` inputs of a candidate refresh.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      sorted_string_values: 1,
      sum_report_count: 2
    ]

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

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source_fields(sources, reports)
    |> Map.merge(pressure_fields(reports))
    |> Map.merge(trust_boundary_fields(reports))
    |> compact_map()
  end

  def resource_projection_report_invalid_activity_input_count(report),
    do: Report.invalid_input_count(report, :activity)

  def resource_projection_report_invalid_resource_summary_input_count(report),
    do: Report.invalid_input_count(report, :resource_summary)

  def resource_projection_spacecraft_id(row), do: Report.spacecraft_id(row)

  def source_resource_projection_report_trust_boundaries(reports),
    do: Report.trust_boundaries(reports)

  defp source_fields(sources, reports) do
    counts = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "resource_projection_report.v1",
      "count" => length(sources),
      "row_count" => sum_report_count(reports, &Report.row_count/1),
      "projected_resource_count" => sum_report_count(reports, &Report.projected_resource_count/1),
      "source_artifact_type_counts" => count_report_field_values(reports, "source_artifact_type"),
      "source_flow_summary_model_counts" =>
        count_report_field_values(reports, "source_flow_summary_model")
    }

    invalid_inputs = %{
      "invalid_activity_input_count" =>
        sum_report_count(reports, &Report.invalid_input_count(&1, :activity)),
      "invalid_resource_summary_input_count" =>
        sum_report_count(reports, &Report.invalid_input_count(&1, :resource_summary)),
      "invalid_activity_input_ids" => invalid_input_ids(reports, :activity),
      "invalid_resource_summary_input_ids" => invalid_input_ids(reports, :resource_summary)
    }

    Map.merge(counts, invalid_inputs)
  end

  defp invalid_input_ids(reports, kind) do
    reports
    |> Enum.flat_map(&Report.invalid_input_ids(&1, kind))
    |> sorted_string_values()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp pressure_fields(reports) do
    routes =
      Map.new(@pressure_routes, fn {field, key_fun, ids_fun, ids_mode} ->
        {field,
         reports
         |> Enum.map(&Report.route_ids(&1, key_fun, ids_fun, ids_mode, field))
         |> merge_string_list_maps()}
      end)

    counts =
      Map.new(@pressure_counts, fn {field, counts_fun} ->
        {field, reports |> Enum.map(counts_fun) |> merge_count_maps()}
      end)

    routes
    |> Map.merge(counts)
    |> Map.merge(direction_fields(reports))
  end

  defp direction_fields(reports) do
    direction_counts = reports |> Enum.map(&Report.direction_counts/1) |> merge_count_maps()

    activity_ids_by_direction =
      reports |> Enum.map(&Report.activity_ids_by_direction/1) |> merge_string_list_maps()

    %{
      "resource_pressure_direction_counts" => direction_counts,
      "resource_pressure_directions" => directions(direction_counts, activity_ids_by_direction),
      "resource_pressure_activity_ids_by_direction" => activity_ids_by_direction,
      "resource_pressure_direction_routing" =>
        direction_routing(direction_counts, activity_ids_by_direction)
    }
  end

  # Routes per direction: how many pressures it carries and which activities.
  defp direction_routing(direction_counts, activity_ids_by_direction) do
    direction_counts = direction_counts || %{}
    activity_ids_by_direction = Report.value_list_map(activity_ids_by_direction) || %{}

    direction_counts
    |> directions(activity_ids_by_direction)
    |> List.wrap()
    |> Map.new(fn direction ->
      route =
        compact_map(%{
          "pressure_count" => Map.get(direction_counts, direction),
          "activity_ids" => Map.get(activity_ids_by_direction, direction, [])
        })

      {direction, route}
    end)
    |> Report.non_empty_map()
  end

  defp directions(direction_counts, activity_ids_by_direction) do
    [map_keys(direction_counts), map_keys(activity_ids_by_direction)]
    |> List.flatten()
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      directions -> directions
    end
  end

  defp map_keys(%{} = map), do: Map.keys(map)
  defp map_keys(_map), do: []

  defp trust_boundary_fields(reports) do
    trust_boundaries = Report.trust_boundaries(reports)

    %{
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    }
  end
end
