defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ValidationSafetyCase do
  @moduledoc false
  # Summarizes the `validation_safety_case_summary.v1` inputs of a candidate refresh.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

  # Evidence rows with a status, as {summary field (also the summaries' own count
  # field), status}.
  @status_counts [
    {"accepted_evidence_count", "accepted_for_use"},
    {"review_required_evidence_count", "review_required"},
    {"blocked_evidence_count", "blocked"}
  ]

  # Counts summed over evidence rows, else taken from the summary.
  @evidence_field_counts [
    "model_accepted_count",
    "model_review_required_count",
    "model_blocked_count",
    "unknown_model_count",
    "readiness_review_required_count",
    "readiness_blocked_count",
    "ready_for_import_count",
    "quality_gate_review_count",
    "quality_gate_blocked_count",
    "schema_error_count",
    "schema_warning_count",
    "schema_validation_report_count",
    "schema_validation_failed_report_count",
    "fixture_passed_count",
    "fixture_failed_count"
  ]

  def summary_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def summary_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "validation_safety_case_summary.v1",
      "count" => length(sources),
      "row_count" => sum_report_count(reports, &Report.evidence_count/1),
      "status_counts" => count_report_field_values(reports, "status"),
      "evidence_status_counts" => merge_counts(reports, &Report.evidence_status_counts/1),
      "input_contract_counts" => merge_counts(reports, &Report.input_contract_counts/1),
      "evidence_refs_by_status" => merge_refs(reports, "status"),
      "evidence_refs_by_contract" => merge_refs(reports, "schema_contract"),
      "trust_boundary_status" => source_report_trust_boundary_status(reports),
      "trust_boundaries" => source_report_trust_boundaries(reports)
    }
    |> Map.merge(
      Map.new(@status_counts, fn {field, status} ->
        {field, sum_report_count(reports, &Report.evidence_status_count(&1, status, field))}
      end)
    )
    |> Map.merge(
      Map.new(@evidence_field_counts, fn field ->
        {field, sum_report_count(reports, &Report.evidence_field_count(&1, field))}
      end)
    )
    |> compact_map()
  end

  defp merge_counts(reports, counts), do: reports |> Enum.map(counts) |> merge_count_maps()

  defp merge_refs(reports, field),
    do: reports |> Enum.map(&Report.refs_by(&1, field)) |> merge_string_list_maps()
end
