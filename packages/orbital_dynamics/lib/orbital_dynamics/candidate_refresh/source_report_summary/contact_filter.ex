defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactFilter do
  @moduledoc false
  # Summarizes the `contact_filter_report.v1` inputs of a candidate refresh.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      normalize_trust_boundaries: 1,
      sorted_string_values: 1,
      source_rows: 2,
      sum_report_count: 2
    ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    identity = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "contact_filter_report.v1",
      "count" => length(sources),
      "row_count" => sum_report_count(reports, &Report.row_count/1),
      "suppressed_candidate_count" =>
        sum_report_count(reports, &Report.suppressed_candidate_count/1),
      "trust_boundary_status" => trust_boundary_status(reports),
      "trust_boundaries" => trust_boundaries(reports)
    }

    suppression = %{
      "invalid_contact_input_count" =>
        sum_report_count(reports, &Report.invalid_contact_input_count/1),
      "invalid_contact_input_ids" => invalid_contact_input_ids(reports),
      "suppressed_reason_counts" =>
        merge_report_values(reports, &Report.suppressed_reason_counts/1, :counts),
      "contact_ids_by_suppressed_reason" =>
        merge_report_values(reports, &Report.contact_ids_by_suppressed_reason/1, :ids)
    }

    direction_counts = merge_report_values(reports, &Report.direction_counts/1, :counts)

    contact_ids_by_direction =
      merge_report_values(reports, &Report.contact_ids_by_direction/1, :ids)

    direction = %{
      "direction_counts" => direction_counts,
      "directions" => directions(direction_counts, contact_ids_by_direction),
      "contact_ids_by_direction" => contact_ids_by_direction,
      "direction_routing" => direction_routing(direction_counts, contact_ids_by_direction)
    }

    identity
    |> Map.merge(suppression)
    |> Map.merge(direction)
    |> Map.merge(station_suppression_fields(reports))
    |> compact_map()
  end

  defp trust_boundaries(reports) do
    reports
    |> Enum.flat_map(&report_trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  defp station_suppression_fields(reports) do
    groupings = Report.station_groupings()

    counts =
      Map.new(groupings, fn {grouping_name, grouping} ->
        {"station_suppression_#{grouping_name}_counts",
         merge_report_values(reports, &Report.station_suppression_counts(&1, grouping), :counts)}
      end)

    total = sum_report_count(reports, &Report.station_suppression_count/1)

    ids =
      for {identifier_name, identifier} <- Report.station_identifiers(),
          {grouping_name, grouping} <- groupings,
          into: %{} do
        {"station_suppression_#{identifier_name}_by_#{grouping_name}",
         merge_report_values(
           reports,
           &Report.station_suppression_ids(&1, grouping, identifier),
           :ids
         )}
      end

    Map.put(Map.merge(counts, ids), "station_suppression_count", total)
  end

  defp merge_report_values(reports, value_fun, :counts),
    do: reports |> Enum.map(value_fun) |> merge_count_maps()

  defp merge_report_values(reports, value_fun, :ids),
    do: reports |> Enum.map(value_fun) |> merge_string_list_maps()

  defp invalid_contact_input_ids(reports) do
    reports
    |> Enum.flat_map(&Report.invalid_contact_input_ids/1)
    |> sorted_string_values()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp directions(direction_counts, contact_ids_by_direction) do
    case direction_names(direction_counts, contact_ids_by_direction) do
      [] -> nil
      directions -> directions
    end
  end

  defp direction_routing(direction_counts, contact_ids_by_direction) do
    direction_counts = direction_counts || %{}
    contact_ids_by_direction = normalized_id_map(contact_ids_by_direction) || %{}

    direction_counts
    |> direction_names(contact_ids_by_direction)
    |> Map.new(fn direction ->
      route =
        compact_map(%{
          "contact_count" => Map.get(direction_counts, direction),
          "contact_ids" => Map.get(contact_ids_by_direction, direction, [])
        })

      {direction, route}
    end)
    |> non_empty_map()
  end

  defp direction_names(direction_counts, contact_ids_by_direction) do
    [map_keys(direction_counts), map_keys(contact_ids_by_direction)]
    |> List.flatten()
    |> sorted_string_values()
  end

  defp normalized_id_map(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_string_values(List.wrap(values)) do
        [] -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  defp normalized_id_map(_value), do: nil

  defp map_keys(%{} = map), do: Map.keys(map)
  defp map_keys(_map), do: []

  defp trust_boundary_status(reports) do
    case trust_boundaries(reports) do
      [] -> "missing"
      _trust_boundaries -> "declared"
    end
  end

  defp report_trust_boundaries(%{"suppressed_candidates" => rows} = report) when is_list(rows) do
    report
    |> source_rows("suppressed_candidates")
    |> Enum.flat_map(&row_trust_boundaries/1)
    |> Kernel.++([
      Map.get(report, "trust_boundary"),
      get_in(report, ["provenance", "trust_boundary"])
    ])
    |> normalize_trust_boundaries()
  end

  defp report_trust_boundaries(_report), do: []

  defp row_trust_boundaries(row) do
    [
      row["trust_boundary"] || row["station_calendar_trust_boundary"] ||
        get_in(row, ["provenance", "trust_boundary"]) ||
        get_in(row, ["source_station_calendar_entry", "provenance", "trust_boundary"]),
      row["source_trust_boundary"],
      get_in(row, ["source_contact_suppression", "trust_boundary"]),
      get_in(row, ["source_contact_suppression", "provenance", "trust_boundary"]),
      get_in(row, ["source_station_calendar_entry", "provenance", "trust_boundary"])
    ]
  end

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
