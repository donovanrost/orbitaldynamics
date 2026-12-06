defmodule Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.TimelineFeedback do
  @moduledoc false
  # Describes where one `timeline_feedback_report.v2` report's operational feedback came from.
  # The summary is `Families.TimelineFeedback.Summary`.

  alias Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback
  alias Orbital.CampaignEvidence.Families.TimelineFeedback.Summary.Report
  alias Orbital.Timeline.Feedback, as: TimelineFeedbackReport

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      report_station_reservation_evidence_count: 1,
      report_station_reservation_expiration_evidence_count: 1
    ]

  # Per-report source counts: {source field, recorded report field, row field}.
  @source_counts [
    {"source_report_status_counts", "status_counts", "status"},
    {"source_feedback_kind_counts", "feedback_kind_counts", "feedback_kind"},
    {"source_match_strategy_counts", "match_strategy_counts", "match_strategy"},
    {"source_scheduler_handoff_status_counts", "scheduler_handoff_status_counts",
     "scheduler_handoff_status"}
  ]

  # The operational feedback source a report records, or one built from its rows.
  def timeline_feedback_report_source(
        %{"operational_feedback_provenance" => %{"sources" => sources}} = report
      )
      when is_list(sources) do
    trust_boundaries = OperationalFeedback.source_timeline_feedback_trust_boundaries(report)

    sources
    |> Enum.find(&(&1["source"] == "timeline_feedback_report.rows"))
    |> case do
      %{} = source -> source
      _source -> %{}
    end
    |> Map.put("trust_boundary_status", trust_boundary_status(trust_boundaries))
    |> put_present("trust_boundaries", trust_boundaries)
  end

  def timeline_feedback_report_source(%{} = report) do
    feedback = TimelineFeedbackReport.operational_feedback(report)
    trust_boundaries = OperationalFeedback.source_timeline_feedback_trust_boundaries(report)

    source = %{
      "source" => "timeline_feedback_report.rows",
      "source_report_contract" =>
        Map.get(report, "schema_contract", "timeline_feedback_report.v2"),
      "source_report_count" => 1,
      "source_report_row_count" => Report.row_count(report),
      "input_keys" => OperationalFeedback.data_keys(feedback),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries,
      "source_station_reservation_evidence_row_count" =>
        report_station_reservation_evidence_count(report),
      "source_station_reservation_expiration_evidence_row_count" =>
        report_station_reservation_expiration_evidence_count(report)
    }

    source_counts =
      Map.new(@source_counts, fn {field, recorded_field, row_field} ->
        counts =
          case Map.get(report, "rows", []) do
            [] -> Map.get(report, recorded_field)
            _rows -> Report.field_counts(report, row_field)
          end

        {field, counts}
      end)

    source
    |> Map.merge(source_counts)
    |> compact_map()
  end

  defp put_present(map, _key, nil), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)

  defp trust_boundary_status([]), do: "missing"
  defp trust_boundary_status(_trust_boundaries), do: "declared"
end
