defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.SchemaValidation do
  @moduledoc false
  # Summarizes the `schema_validation_report.v1` inputs of a candidate refresh.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      count_source_report_values: 1,
      merge_count_maps: 1,
      numeric_report_count: 2,
      source_report_trust_boundaries: 1,
      sum_report_count: 2
    ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)
    trust_boundaries = source_report_trust_boundaries(reports)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "schema_validation_report.v1",
      "count" => length(sources),
      "row_count" => length(sources),
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries,
      "status_counts" => count_report_field_values(reports, "status"),
      "validated_contract_counts" => count_report_field_values(reports, "validated_contract"),
      "validation_mode_counts" => count_report_field_values(reports, "validation_mode"),
      "error_count" => count_or_length(reports, "error_count", "errors"),
      "warning_count" => count_or_length(reports, "warning_count", "warnings"),
      "remediation_count" => count_or_length(reports, "remediation_count", "remediation"),
      "remediation_action_counts" => remediation_counts(reports, "action"),
      "remediation_category_counts" => remediation_counts(reports, "category"),
      "remediation_path_counts" => remediation_counts(reports, "path")
    }
    |> compact_map()
  end

  # A report's recorded count, or the length of the list it records when that is zero.
  defp count_or_length(reports, count_field, list_field) do
    sum_report_count(reports, fn report ->
      case numeric_report_count(report, count_field) do
        0 -> length(Map.get(report, list_field, []))
        count -> count
      end
    end)
  end

  defp remediation_counts(reports, field) do
    reports
    |> Enum.map(fn report ->
      report
      |> Map.get("remediation", [])
      |> Enum.map(&EncodedValue.stringify_keys/1)
      |> Enum.map(&Map.get(&1, field))
      |> count_source_report_values()
    end)
    |> merge_count_maps()
  end
end
