defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.Constraint do
  @moduledoc false
  # Summarizes the `constraint_report.v1` inputs of a candidate refresh. Row values
  # are read the way constraint source objectives read them.

  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.Constraint, as: SourceObjectives
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_source_report_values: 1,
      merge_count_maps: 1,
      normalize_trust_boundaries: 1,
      source_report_trust_boundaries: 1,
      sum_report_count: 2
    ]

  # Row value counts as {summary field, source objective reader}; `{:each, reader}`
  # counts every value of a reader returning a list.
  @row_value_counts [
    {"ground_station_counts", &SourceObjectives.station_id/1},
    {"constraint_metric_counts", &SourceObjectives.metric/1},
    {"constraint_id_counts", &SourceObjectives.id/1},
    {"source_activity_id_counts", {:each, &SourceObjectives.source_activity_ids/1}},
    {"constraint_resource_counts", &SourceObjectives.resource_id/1},
    {"constraint_spacecraft_counts", &SourceObjectives.spacecraft_id/1}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "constraint_report.v1",
      "count" => length(sources),
      "trust_boundary_status" =>
        case trust_boundaries(reports) do
          [] -> "missing"
          _trust_boundaries -> "declared"
        end,
      "trust_boundaries" => trust_boundaries(reports),
      "row_count" => sum_report_count(reports, &length(rows(&1))),
      "downlink_gap_row_count" => sum_report_count(reports, &count_rows(&1, :downlink_gap?)),
      "resource_margin_row_count" =>
        sum_report_count(reports, &count_rows(&1, :resource_margin_gap?)),
      "status_counts" => merge_counts(reports, &status_counts/1)
    }
    |> Map.merge(
      Map.new(@row_value_counts, fn {field, read} ->
        {field, merge_counts(reports, &row_value_counts(&1, read))}
      end)
    )
    |> compact_map()
  end

  defp trust_boundaries(reports) do
    reports
    |> Enum.flat_map(&report_trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  # Rows inherit the report's trust boundary when they declare none.
  defp report_trust_boundaries(%{"rows" => rows} = report) when is_list(rows) do
    report_trust_boundary = report_trust_boundary(report)

    rows
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> Enum.map(&Map.put_new(&1, "_source_report_trust_boundary", report_trust_boundary))
    |> Enum.map(&SourceObjectives.trust_boundary/1)
    |> Kernel.++(source_report_trust_boundaries([report]))
  end

  defp report_trust_boundaries(%{} = report), do: source_report_trust_boundaries([report])

  defp report_trust_boundary(report) do
    report = EncodedValue.stringify_keys(report)

    Map.get(report, "trust_boundary") ||
      get_in(report, ["provenance", "trust_boundary"]) ||
      get_in(report, ["metadata", "trust_boundary"]) ||
      get_in(report, ["assumptions", "trust_boundary"])
  end

  defp rows(report), do: Map.get(report, "rows", [])

  # Rows the source objectives consider a downlink gap or resource margin gap.
  defp count_rows(report, gap?) do
    report
    |> rows()
    |> Enum.count(&apply(SourceObjectives, gap?, [EncodedValue.stringify_keys(&1)]))
  end

  defp status_counts(report) do
    report
    |> rows()
    |> Enum.map(&(&1 |> Map.get("status") |> NormalizedToken.value()))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  defp row_value_counts(report, {:each, read}) do
    report
    |> rows()
    |> Enum.flat_map(&(&1 |> EncodedValue.stringify_keys() |> read.() |> Kernel.||([])))
    |> count_source_report_values()
  end

  defp row_value_counts(report, read) do
    report
    |> rows()
    |> Enum.map(&(&1 |> EncodedValue.stringify_keys() |> read.()))
    |> count_source_report_values()
  end

  defp merge_counts(reports, counts), do: reports |> Enum.map(counts) |> merge_count_maps()
end
