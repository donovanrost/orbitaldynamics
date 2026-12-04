defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.LinkCapacity do
  @moduledoc false
  # Summarizes the link capacity inputs of a candidate refresh: `link_capacity_report.v1`
  # reports and `link_capacity_summary.v1` / `relay_data_path_summary.v1` summaries.

  alias __MODULE__.Report
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_numeric_maps: 1,
      merge_string_list_maps: 1,
      merge_string_lists: 1,
      normalize_trust_boundaries: 1,
      sum_report_count: 2,
      sum_report_numeric_values: 2
    ]

  @row_counts ~w(
    row_count selected_shortfall_row_count actual_shortfall_row_count
    actual_throughput_row_count capacity_adjusted_throughput_row_count
  )

  @throughput_fields ~w(
    capacity_adjusted_throughput_mb selected_capacity_adjusted_throughput_mb
    unused_capacity_adjusted_throughput_mb
  )

  @relay_ids ~w(relay_route_ids source_spacecraft_ids relay_spacecraft_ids ground_downlink_contact_ids)
  @relay_statuses ~w(custody_status latency_status risk_status)

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> Report.normalize(report) end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract(reports),
      "count" => length(sources),
      "source_summary_model_counts" => count_report_field_values(reports, "source_summary_model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(reports, "source_summary_schema_contract"),
      "source_artifact_type_counts" => count_report_field_values(reports, "source_artifact_type"),
      "trust_boundary_status" => trust_boundary_status(reports),
      "trust_boundaries" => trust_boundaries(reports)
    }

    station_and_spacecraft_ids = grouped_id_fields(reports, ~w(ground_station spacecraft))

    requirement_status_counts =
      merge_report_values(reports, &Report.requirement_status_counts/1, :counts)

    requirement_status_ids = grouped_id_fields(reports, ~w(requirement_status))

    row_counts =
      for field <- @row_counts, into: %{} do
        {field, sum_report_count(reports, &Report.row_count(&1, field))}
      end

    station_and_spacecraft_counts = %{
      "ground_station_counts" =>
        merge_report_values(reports, &Report.ground_station_counts/1, :counts),
      "spacecraft_counts" => merge_report_values(reports, &Report.spacecraft_counts/1, :counts)
    }

    throughput_totals =
      for field <- @throughput_fields, into: %{} do
        {"#{field}_total", sum_report_numeric_values(reports, &Report.numeric_total(&1, field))}
      end

    throughput_by_ground_station =
      for field <- @throughput_fields, into: %{} do
        {"#{field}_by_ground_station",
         merge_report_values(
           reports,
           &Report.numeric_values_by_ground_station(&1, field),
           :numbers
         )}
      end

    lineage =
      for kind <- ~w(selected actual_throughput),
          value <- Report.identifiers() ++ ["contact_id_counts"],
          into: %{} do
        {"#{kind}_#{value}", lineage_value(reports, kind, value)}
      end

    direction = direction_fields(reports)

    relay_counts =
      for field <- ~w(relay_route_count direct_downlink_route_count), into: %{} do
        {field, reports |> sum_report_count(&Report.route_count(&1, field)) |> non_zero_count()}
      end

    relay_ids =
      for field <- @relay_ids, into: %{} do
        {field, sorted_report_values(reports, &Report.relay_ids(&1, field))}
      end

    relay_ids_by_ground_station =
      merge_report_values(reports, &Report.relay_route_ids_by(&1, "ground_station_id"), :ids)

    relay_status_counts =
      for status <- @relay_statuses, into: %{} do
        {"relay_#{status}_counts",
         merge_report_values(reports, &Report.relay_status_counts(&1, status), :counts)}
      end

    relay_ids_by_status =
      for status <- @relay_statuses, into: %{} do
        {"relay_route_ids_by_#{status}",
         merge_report_values(reports, &Report.relay_route_ids_by(&1, status), :ids)}
      end

    [
      source,
      station_and_spacecraft_ids,
      %{"downlink_requirement_status_counts" => requirement_status_counts},
      requirement_status_ids,
      row_counts,
      station_and_spacecraft_counts,
      throughput_totals,
      throughput_by_ground_station,
      lineage,
      direction,
      relay_counts,
      relay_ids,
      %{"relay_route_ids_by_ground_station" => relay_ids_by_ground_station},
      relay_status_counts,
      relay_ids_by_status
    ]
    |> Enum.reduce(&Map.merge(&2, &1))
    |> compact_map()
  end

  def source_link_capacity_report_trust_boundaries(report), do: trust_boundaries(report)

  defp grouped_id_fields(reports, groupings) do
    for grouping <- groupings, identifier <- Report.identifiers(), into: %{} do
      {"#{identifier}_by_#{grouping}",
       merge_report_values(reports, &Report.grouped_ids(&1, grouping, identifier), :ids)}
    end
  end

  defp lineage_value(reports, kind, "contact_id_counts"),
    do: merge_report_values(reports, &Report.lineage_contact_id_counts(&1, kind), :counts)

  defp lineage_value(reports, kind, identifier),
    do: merge_report_values(reports, &Report.lineage_ids(&1, kind, identifier), :lists)

  defp direction_fields(reports) do
    direction_counts = merge_report_values(reports, &Report.direction_counts/1, :counts)

    ids_by_direction =
      Enum.map(Report.identifiers(), fn identifier ->
        {identifier,
         merge_report_values(reports, &Report.grouped_ids(&1, "direction", identifier), :ids)}
      end)

    throughput_by_direction =
      Enum.map(@throughput_fields, fn field ->
        {field,
         merge_report_values(reports, &Report.numeric_values_by_direction(&1, field), :numbers)}
      end)

    route_maps =
      [{"contact_count", direction_counts} | ids_by_direction] ++ throughput_by_direction

    %{
      "direction_counts" => direction_counts,
      "directions" => route_maps |> direction_names() |> non_empty_list(),
      "direction_routing" => direction_routing(route_maps)
    }
    |> Map.merge(Map.new(ids_by_direction, fn {id, ids} -> {"#{id}_by_direction", ids} end))
    |> Map.merge(
      Map.new(throughput_by_direction, fn {field, values} -> {"#{field}_by_direction", values} end)
    )
  end

  # One route per direction named by any of the maps; ids default to [].
  defp direction_routing(route_maps) do
    route_maps = Enum.map(route_maps, fn {field, values} -> {field, map_or_empty(values)} end)

    route_maps
    |> direction_names()
    |> Map.new(fn direction ->
      route =
        Map.new(route_maps, fn {field, values} ->
          {field, Map.get(values, direction, route_default(field))}
        end)

      {direction, compact_map(route)}
    end)
    |> non_empty_map()
  end

  defp route_default(field) do
    if field in Report.identifiers(), do: [], else: nil
  end

  defp direction_names(route_maps) do
    route_maps
    |> Enum.flat_map(fn {_field, values} -> values |> map_or_empty() |> Map.keys() end)
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp merge_report_values(reports, value_fun, kind) do
    values = Enum.map(reports, value_fun)

    case kind do
      :counts -> merge_count_maps(values)
      :ids -> merge_string_list_maps(values)
      :numbers -> merge_numeric_maps(values)
      :lists -> merge_string_lists(values)
    end
  end

  defp sorted_report_values(reports, value_fun) do
    reports
    |> Enum.flat_map(&(value_fun.(&1) || []))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> non_empty_list()
  end

  defp contract(reports) do
    reports
    |> Enum.map(
      &(Map.get(&1, "source_summary_schema_contract") || Map.get(&1, "schema_contract"))
    )
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> "link_capacity_report.v1"
    end
  end

  defp trust_boundary_status(reports) do
    case trust_boundaries(reports) do
      [] -> "missing"
      _trust_boundaries -> "declared"
    end
  end

  defp trust_boundaries(reports) when is_list(reports) do
    reports
    |> Enum.flat_map(&trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  defp trust_boundaries(%{"rows" => rows} = report) when is_list(rows) do
    rows
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> Enum.map(&row_trust_boundary/1)
    |> Kernel.++(report_trust_boundaries(report))
    |> normalized_trust_boundaries()
  end

  defp trust_boundaries(%{} = report) do
    report = EncodedValue.stringify_keys(report)

    [row_trust_boundary(report) | report_trust_boundaries(report)]
    |> normalized_trust_boundaries()
  end

  defp trust_boundaries(_report), do: []

  defp row_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      get_in(row, ["source_link_capacity", "trust_boundary"]) ||
      get_in(row, ["source_link_capacity", "provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp report_trust_boundaries(report) do
    [Map.get(report, "trust_boundary"), get_in(report, ["provenance", "trust_boundary"])]
  end

  defp normalized_trust_boundaries(values) do
    values
    |> Enum.map(&EncodedValue.value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp non_zero_count(count) when is_integer(count) and count > 0, do: count
  defp non_zero_count(_count), do: nil

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_value), do: %{}

  defp non_empty_list([]), do: nil
  defp non_empty_list(values), do: values

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
