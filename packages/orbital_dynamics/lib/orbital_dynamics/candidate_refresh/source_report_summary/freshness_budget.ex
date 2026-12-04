defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.FreshnessBudget do
  @moduledoc false
  # Summarizes the `freshness_report.v1` and `refresh_budget_report.v1` inputs of a
  # candidate refresh.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_source_report_values: 1,
      count_values: 1,
      numeric_report_count: 2,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      sum_report_count: 2
    ]

  def freshness_report_input_summary([]), do: nil

  # Fields are computed in the order the summaries have always used, so malformed
  # input raises the same error as before.
  def freshness_report_input_summary(sources) do
    summary(sources, "freshness_report.v1", fn reports ->
      status_counts =
        reports
        |> Enum.map(&(Map.get(&1, "status") || Map.get(&1, "freshness_status")))
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.frequencies()

      stale_reasons = reasons(reports, "stale")
      unknown_reasons = reasons(reports, "unknown")

      %{
        "status_counts" => status_counts,
        "stale_reason_count" => sum_report_count(reports, &length(reasons(&1, "stale"))),
        "stale_reasons" => sorted_or_nil(stale_reasons),
        "stale_reason_counts" => count_source_report_values(stale_reasons),
        "unknown_reason_count" => sum_report_count(reports, &length(reasons(&1, "unknown"))),
        "unknown_reasons" => sorted_or_nil(unknown_reasons),
        "unknown_reason_counts" => count_source_report_values(unknown_reasons)
      }
    end)
  end

  def refresh_budget_report_input_summary([]), do: nil

  def refresh_budget_report_input_summary(sources) do
    summary(sources, "refresh_budget_report.v1", fn reports ->
      %{
        "invalid_candidate_limit_policy_count" =>
          Enum.count(reports, &(Map.get(&1, "invalid_candidate_limit_policy") == true)),
        "invalid_candidate_limit_policy_reason_counts" =>
          reports
          |> Enum.map(&Map.get(&1, "invalid_candidate_limit_policy_reason"))
          |> count_values(),
        "input_candidate_count" => candidate_count(reports, "input_candidate_count"),
        "kept_candidate_count" => candidate_count(reports, "kept_candidate_count"),
        "dropped_candidate_count" => candidate_count(reports, "dropped_candidate_count"),
        "kept_candidate_ids" => candidate_ids(reports, "kept_candidate_ids"),
        "dropped_candidate_ids" => candidate_ids(reports, "dropped_candidate_ids")
      }
    end)
  end

  defp summary(sources, contract, family_fields) do
    reports = Enum.map(sources, fn {_path, report} -> report end)
    trust_boundaries = source_report_trust_boundaries(reports)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract,
      "count" => length(sources),
      "row_count" => length(sources),
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    }
    |> Map.merge(family_fields.(reports))
    |> compact_map()
  end

  # The stale (or unknown) reasons a report lists, then those it counts.
  defp reasons(reports, kind) when is_list(reports),
    do: Enum.flat_map(reports, &reasons(&1, kind))

  defp reasons(report, kind) do
    list_value(Map.get(report, "#{kind}_reasons")) ++
      Map.keys(Map.get(report, "#{kind}_reason_counts") || %{})
  end

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []

  defp sorted_or_nil(values) do
    case sorted_string_values(values) do
      [] -> nil
      sorted_values -> sorted_values
    end
  end

  defp candidate_count(reports, field),
    do: sum_report_count(reports, &numeric_report_count(&1, field))

  defp candidate_ids(reports, field),
    do: reports |> Enum.flat_map(&Map.get(&1, field, [])) |> sorted_string_values()
end
