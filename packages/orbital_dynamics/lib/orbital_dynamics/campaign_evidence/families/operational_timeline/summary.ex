defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.Summary do
  @moduledoc """
  The summary declaration of the `operational_timeline_report.v2` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report.
  """

  alias __MODULE__.Report
  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      report_station_reservation_evidence_count: 1,
      report_station_reservation_expiration_evidence_count: 1
    ]

  # Row values counted by value: {summary field, row field}.
  @row_value_counts [
    {"operational_kind_counts", "operational_kind"},
    {"activity_id_counts", :activity_id},
    {"activity_status_counts", "status"},
    {"approval_status_counts", "approval_status"},
    {"required_operator_action_counts", "required_operator_action"},
    {"scheduler_handoff_status_counts", "scheduler_handoff_status"}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "operational_timeline_report.v2"},
        trust: %{
          row: [],
          report: [{:fun, &TrustBoundaries.report_boundaries(&1, :operational_timeline)}]
        },
        counts: false
      },
      steps: [
        {:fields,
         [
           {"station_reservation_evidence_row_count", :sum_count,
            &report_station_reservation_evidence_count/1},
           {"station_reservation_expiration_evidence_row_count", :sum_count,
            &report_station_reservation_expiration_evidence_count/1},
           {"row_count", :sum_count, &Report.row_count/1}
         ] ++
           for(
             {field, row_field} <- @row_value_counts,
             do: {field, :count_maps, &row_value_counts(&1, row_field)}
           ) ++
           for(
             {feedback, predicate} <- Report.feedback(),
             do: {"#{feedback}_feedback_count", :sum_count, &Report.feedback_count(&1, predicate)}
           ) ++
           for(
             {field, issue} <- Report.integrity_issue_counts(),
             do: {field, :sum_count, &Report.issue_count(&1, issue)}
           ) ++
           [{"timeline_integrity_issue_type_counts", :count_maps, &Report.issue_type_counts/1}]},
        {:put, "input_keys",
         fn reports ->
           reports |> Enum.flat_map(&Report.input_keys/1) |> Enum.uniq() |> Enum.sort()
         end}
      ]
    }
  end

  defp row_value_counts(report, :activity_id), do: Report.activity_id_counts(report)
  defp row_value_counts(report, row_field), do: Report.value_counts(report, row_field)
end
