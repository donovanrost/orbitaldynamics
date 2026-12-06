defmodule Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.TimelineDiffIntegrity do
  @moduledoc false
  # The per-report source fields operational feedback records for timeline diff reports. The
  # summaries of the reports are `Families.TimelineDiff.Summary` and
  # `Families.TimelineIntegrity.Summary`.

  alias Orbital.CampaignEvidence.Families.TimelineDiff.Summary

  alias Orbital.CampaignEvidence.Families.TimelineDiff.Summary.Report,
    as: TimelineDiffReport

  alias Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  def timeline_diff_report_source(%{} = report) do
    trust_boundaries = OperationalFeedback.source_timeline_diff_trust_boundaries(report)

    base = %{
      "source" => "timeline_diff_report.rows",
      "source_report_contract" => Map.get(report, "schema_contract", "timeline_diff_report.v2"),
      "source_report_count" => 1,
      "source_report_row_count" => TimelineDiffReport.row_count(report),
      "input_keys" =>
        report
        |> OperationalFeedback.timeline_diff_report_feedback()
        |> OperationalFeedback.data_keys(),
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    }

    counts = %{
      "source_activity_id_counts" => TimelineDiffReport.activity_id_counts(report, :source),
      "replacement_activity_id_counts" =>
        TimelineDiffReport.activity_id_counts(report, :replacement),
      "source_removed_downlink_count" =>
        TimelineDiffReport.change_count(report, :removed_downlink),
      "source_removed_observation_count" =>
        TimelineDiffReport.change_count(report, :removed_observation),
      "source_diff_status_counts" =>
        TimelineDiffReport.source_status_counts(report, "diff_status_counts", "diff_status"),
      "source_required_operator_action_counts" =>
        TimelineDiffReport.source_status_counts(
          report,
          "required_operator_action_counts",
          "required_operator_action"
        )
    }

    changed_counts =
      Map.new(Summary.changed_counts(), fn {field, change} ->
        {"source_" <> field, TimelineDiffReport.change_count(report, change)}
      end)

    base |> Map.merge(counts) |> Map.merge(changed_counts) |> compact_map()
  end
end
