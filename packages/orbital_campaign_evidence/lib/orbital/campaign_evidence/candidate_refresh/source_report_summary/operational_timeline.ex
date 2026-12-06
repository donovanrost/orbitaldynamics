defmodule Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.OperationalTimeline do
  @moduledoc false
  # Describes a single `operational_timeline_report.v2` report as the source of operational
  # feedback. The summary is `Families.OperationalTimeline.Summary`.

  alias Orbital.CampaignEvidence.Families.OperationalTimeline.Summary.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      report_station_reservation_evidence_count: 1,
      report_station_reservation_expiration_evidence_count: 1
    ]

  def operational_timeline_report_source(%{} = report) do
    trust_boundaries = trust_boundaries(report)

    source = %{
      "source" => "operational_timeline_report.rows",
      "source_report_contract" =>
        Map.get(report, "schema_contract", "operational_timeline_report.v2"),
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
      Map.new(Report.integrity_issue_counts(), fn {field, issue} ->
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

  defp trust_boundaries(report_or_reports),
    do: OperationalFeedback.source_operational_timeline_trust_boundaries(report_or_reports)

  defp trust_boundary_status([]), do: "missing"
  defp trust_boundary_status(_trust_boundaries), do: "declared"
end
