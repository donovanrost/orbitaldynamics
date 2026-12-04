defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.CandidateDiffRejection do
  @moduledoc false
  # Summarizes the `candidate_diff_report.v1` and `candidate_rejection_report.v1`
  # inputs of a candidate refresh.

  alias __MODULE__.CandidateDiffReport
  alias __MODULE__.CandidateRejectionReport

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_source_report_values: 1,
      merge_count_maps: 1,
      normalize_trust_boundaries: 1,
      numeric_report_count: 2,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

  def candidate_diff_report_input_summary([]), do: nil

  # Fields are computed in the order the summaries have always used, so malformed
  # input raises the same error as before.
  def candidate_diff_report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    summary = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "candidate_diff_report.v1",
      "count" => length(reports),
      # Only the reports' own trust boundaries decide the status.
      "trust_boundary_status" => source_report_trust_boundary_status(reports),
      "trust_boundaries" =>
        reports
        |> source_report_trust_boundaries()
        |> Kernel.++(
          reports
          |> Enum.flat_map(&CandidateDiffReport.rows/1)
          |> Enum.flat_map(&CandidateDiffReport.trust_boundaries/1)
        )
        |> normalize_trust_boundaries(),
      "row_count" => sum_report_count(reports, &CandidateDiffReport.row_count/1),
      "retained_candidate_count" =>
        sum_report_count(reports, &CandidateDiffReport.candidate_count(&1, "retained_candidates")),
      "new_candidate_count" =>
        sum_report_count(reports, &CandidateDiffReport.candidate_count(&1, "new_candidates")),
      "invalidated_candidate_count" =>
        sum_report_count(
          reports,
          &CandidateDiffReport.candidate_count(&1, "invalidated_candidates")
        ),
      "diff_reason_counts" =>
        merge_counts(reports, &CandidateDiffReport.value_counts(&1, "diff_reason")),
      "invalidated_reason_counts" =>
        merge_counts(reports, &CandidateDiffReport.value_counts(&1, "invalidated_reason")),
      "semantic_change_reason_counts" =>
        merge_counts(
          reports,
          &CandidateDiffReport.list_value_counts(&1, "semantic_change_reasons")
        ),
      "candidate_diff_changed_field_counts" =>
        merge_counts(
          reports,
          &CandidateDiffReport.list_value_counts(&1, "candidate_diff_changed_fields")
        )
    }

    rows = Enum.flat_map(reports, &CandidateDiffReport.rows/1)

    summary
    |> Map.merge(%{
      "candidate_diff_candidate_id_counts" =>
        rows |> Enum.map(&CandidateDiffReport.candidate_id/1) |> count_source_report_values(),
      "candidate_diff_ground_station_counts" =>
        rows |> Enum.map(&CandidateDiffReport.ground_station_id/1) |> count_source_report_values()
    })
    |> compact_map()
  end

  def candidate_rejection_report_input_summary([]), do: nil

  def candidate_rejection_report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "candidate_rejection_report.v1",
      "count" => length(sources),
      "trust_boundary_status" =>
        case candidate_rejection_trust_boundaries(reports) do
          [] -> "missing"
          _trust_boundaries -> "declared"
        end,
      "trust_boundaries" => candidate_rejection_trust_boundaries(reports),
      "row_count" => sum_report_count(reports, &CandidateRejectionReport.row_count/1),
      "rejected_count" => sum_report_count(reports, &numeric_report_count(&1, "rejected_count")),
      "reviewable_count" =>
        sum_report_count(reports, &numeric_report_count(&1, "reviewable_count")),
      "invalid_candidate_input_count" =>
        sum_report_count(reports, &numeric_report_count(&1, "invalid_candidate_input_count")),
      "rejection_reason_counts" =>
        merge_counts(reports, &CandidateRejectionReport.rejection_reason_counts/1),
      "required_operator_action_counts" =>
        merge_counts(reports, &CandidateRejectionReport.required_action_counts/1),
      "candidate_rejection_candidate_id_counts" =>
        merge_counts(reports, &CandidateRejectionReport.candidate_id_counts/1),
      "candidate_rejection_ground_station_counts" =>
        merge_counts(reports, &CandidateRejectionReport.ground_station_counts/1)
    }
    |> compact_map()
  end

  defp candidate_rejection_trust_boundaries(reports) do
    reports
    |> source_report_trust_boundaries()
    |> Kernel.++(Enum.flat_map(reports, &CandidateRejectionReport.trust_boundaries/1))
    |> normalize_trust_boundaries()
  end

  defp merge_counts(reports, counts), do: reports |> Enum.map(counts) |> merge_count_maps()
end
