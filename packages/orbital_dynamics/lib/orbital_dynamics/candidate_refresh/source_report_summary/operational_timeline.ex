defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.OperationalTimeline do
  @moduledoc false
  # Summarizes the `operational_timeline_report.v1` inputs of a candidate refresh,
  # and describes a single report as the source of operational feedback.

  alias __MODULE__.Report
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      merge_count_maps: 1,
      report_station_reservation_evidence_count: 1,
      report_station_reservation_expiration_evidence_count: 1,
      sum_report_count: 2
    ]

  # Row values counted by value: {summary field, row field}.
  @row_value_counts [
    {"operational_kind_counts", "operational_kind"},
    {"activity_id_counts", :activity_id},
    {"activity_status_counts", "status"},
    {"approval_status_counts", "approval_status"},
    {"required_operator_action_counts", "required_operator_action"},
    {"cadence_import_status_counts", "cadence_import_status"}
  ]

  @integrity_issue_counts [
    {"timeline_integrity_issue_count", :timeline},
    {"dependency_integrity_issue_count", :dependency},
    {"exclusivity_integrity_issue_count", :exclusivity}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "operational_timeline_report.v1",
      "count" => length(sources),
      "station_reservation_evidence_row_count" =>
        sum_report_count(reports, &report_station_reservation_evidence_count/1),
      "station_reservation_expiration_evidence_row_count" =>
        sum_report_count(reports, &report_station_reservation_expiration_evidence_count/1)
    }

    rows = %{
      "row_count" => sum_report_count(reports, &Report.row_count/1),
      "input_keys" =>
        reports |> Enum.flat_map(&Report.input_keys/1) |> Enum.uniq() |> Enum.sort(),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries(reports)),
      "trust_boundaries" => trust_boundaries(reports)
    }

    value_counts =
      Map.new(@row_value_counts, fn {field, row_field} ->
        {field, reports |> Enum.map(&row_value_counts(&1, row_field)) |> merge_count_maps()}
      end)

    feedback_counts =
      Map.new(Report.feedback(), fn {feedback, row_predicate} ->
        {"#{feedback}_feedback_count",
         sum_report_count(reports, &Report.feedback_count(&1, row_predicate))}
      end)

    integrity =
      @integrity_issue_counts
      |> Map.new(fn {field, issue} ->
        {field, sum_report_count(reports, &Report.issue_count(&1, issue))}
      end)
      |> Map.put(
        "timeline_integrity_issue_type_counts",
        reports |> Enum.map(&Report.issue_type_counts/1) |> merge_count_maps()
      )

    source
    |> Map.merge(rows)
    |> Map.merge(value_counts)
    |> Map.merge(feedback_counts)
    |> Map.merge(integrity)
    |> compact_map()
  end

  def operational_timeline_report_source(%{} = report) do
    trust_boundaries = trust_boundaries(report)

    source = %{
      "source" => "operational_timeline_report.rows",
      "source_report_contract" =>
        Map.get(report, "schema_contract", "operational_timeline_report.v1"),
      "source_report_count" => 1,
      "input_keys" => report |> Report.input_keys() |> Enum.uniq() |> Enum.sort(),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries
    }

    row_count = Report.row_count(report)

    feedback_counts =
      Map.new(Report.feedback(), fn {feedback, row_predicate} ->
        {"source_#{feedback}_feedback_count", Report.feedback_count(report, row_predicate)}
      end)

    evidence_counts = %{
      "source_station_reservation_evidence_row_count" =>
        report_station_reservation_evidence_count(report),
      "source_station_reservation_expiration_evidence_row_count" =>
        report_station_reservation_expiration_evidence_count(report)
    }

    integrity =
      Map.new(@integrity_issue_counts, fn {field, issue} ->
        {"source_#{field}", Report.issue_count(report, issue)}
      end)

    required_operator_action_counts = Report.required_operator_action_counts(report)

    source
    |> Map.put("source_report_row_count", row_count)
    |> Map.merge(feedback_counts)
    |> Map.merge(evidence_counts)
    |> Map.merge(integrity)
    |> Map.put("source_required_operator_action_counts", required_operator_action_counts)
    |> compact_map()
  end

  def operational_timeline_report_integrity_issue_count(report),
    do: Report.issue_count(report, :timeline)

  defp row_value_counts(report, :activity_id), do: Report.activity_id_counts(report)
  defp row_value_counts(report, row_field), do: Report.value_counts(report, row_field)

  defp trust_boundaries(report_or_reports),
    do: OperationalFeedback.source_operational_timeline_trust_boundaries(report_or_reports)

  defp trust_boundary_status([]), do: "missing"
  defp trust_boundary_status(_trust_boundaries), do: "declared"
end
