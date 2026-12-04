defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ResourceFilter do
  @moduledoc false
  # Summarizes the `resource_filter_report.v1` inputs of a candidate refresh.

  alias __MODULE__.Report
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      sorted_string_values: 1,
      sum_report_count: 2
    ]

  @candidate_counts [
    {"suppressed_reason_counts", &Report.suppressed_reason_counts/1},
    {"resource_filter_spacecraft_counts", &Report.spacecraft_counts/1},
    {"resource_filter_resource_counts", &Report.resource_counts/1},
    {"resource_filter_blocking_dimension_counts", &Report.blocking_dimension_counts/1}
  ]

  @candidate_ids [
    {"candidate_ids_by_suppressed_reason", &Report.candidate_ids_by_suppressed_reason/1},
    {"candidate_ids_by_spacecraft", &Report.candidate_ids_by_spacecraft/1},
    {"candidate_ids_by_resource", &Report.candidate_ids_by_resource/1},
    {"candidate_ids_by_blocking_dimension", &Report.candidate_ids_by_blocking_dimension/1}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source_fields(sources, reports)
    |> Map.merge(direction_fields(reports))
    |> Map.merge(candidate_fields(reports))
    |> compact_map()
  end

  # The report shape a preserved resource filter summary stands for.
  def report_from_summary(%{} = summary) do
    summary = EncodedValue.stringify_keys(summary)

    summary
    |> Map.put("suppressed_candidates", Map.get(summary, "review_rows", []))
    |> Map.put(
      "invalid_resource_summary_inputs",
      Map.get(summary, "invalid_resource_summary_inputs", [])
    )
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  def invalid_resource_summary_input_count(report),
    do: Report.invalid_resource_summary_input_count(report)

  def source_resource_filter_report_trust_boundaries(report_or_reports),
    do: Report.trust_boundaries(report_or_reports)

  defp source_fields(sources, reports) do
    trust_boundaries = Report.trust_boundaries(reports)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract(reports),
      "count" => length(sources),
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries,
      "source_summary_model_counts" => count_report_field_values(reports, "source_summary_model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(reports, "source_summary_schema_contract"),
      "source_artifact_type_counts" => count_report_field_values(reports, "source_artifact_type"),
      "row_count" => sum_report_count(reports, &Report.row_count/1),
      "suppressed_candidate_count" =>
        sum_report_count(reports, &Report.suppressed_candidate_count/1),
      "invalid_resource_summary_input_count" =>
        sum_report_count(reports, &Report.invalid_resource_summary_input_count/1),
      "invalid_resource_summary_input_ids" =>
        reports
        |> Enum.flat_map(&Report.invalid_resource_summary_input_ids/1)
        |> sorted_string_values()
        |> non_empty_list()
    }
  end

  # The one contract the reports declare, or the family contract when they disagree.
  defp contract(reports) do
    reports
    |> Enum.map(&Report.contract/1)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> "resource_filter_report.v1"
    end
  end

  defp direction_fields(reports) do
    direction_counts = reports |> Enum.map(&Report.direction_counts/1) |> merge_count_maps()

    candidate_ids_by_direction =
      reports |> Enum.map(&Report.candidate_ids_by_direction/1) |> merge_string_list_maps()

    %{
      "direction_counts" => direction_counts,
      "directions" =>
        direction_counts
        |> directions(candidate_ids_by_direction)
        |> Enum.reject(&(&1 in [nil, ""]))
        |> sorted_strings()
        |> non_empty_list(),
      "candidate_ids_by_direction" => candidate_ids_by_direction,
      "direction_routing" => direction_routing(direction_counts, candidate_ids_by_direction)
    }
  end

  # Routes per direction: how many suppressed candidates it carries and which.
  defp direction_routing(direction_counts, candidate_ids_by_direction) do
    direction_counts = direction_counts || %{}
    candidate_ids_by_direction = Report.value_list_map(candidate_ids_by_direction) || %{}

    direction_counts
    |> directions(candidate_ids_by_direction)
    |> sorted_strings()
    |> Map.new(fn direction ->
      route =
        compact_map(%{
          "candidate_count" => Map.get(direction_counts, direction),
          "candidate_ids" => Map.get(candidate_ids_by_direction, direction, [])
        })

      {direction, route}
    end)
    |> Report.non_empty_map()
  end

  defp directions(direction_counts, candidate_ids_by_direction),
    do: List.flatten([map_keys(direction_counts), map_keys(candidate_ids_by_direction)])

  defp map_keys(%{} = map), do: Map.keys(map)
  defp map_keys(_map), do: []

  defp sorted_strings(values), do: values |> Enum.map(&to_string/1) |> Enum.uniq() |> Enum.sort()

  defp candidate_fields(reports) do
    counts =
      Map.new(@candidate_counts, fn {field, counts_fun} ->
        {field, reports |> Enum.map(counts_fun) |> merge_count_maps()}
      end)

    ids =
      Map.new(@candidate_ids, fn {field, ids_fun} ->
        {field, reports |> Enum.map(ids_fun) |> merge_string_list_maps()}
      end)

    Map.merge(counts, ids)
  end

  defp non_empty_list([]), do: nil
  defp non_empty_list(values), do: values
end
