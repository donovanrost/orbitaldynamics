defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineFeedback.Summary do
  @moduledoc """
  The summary declaration of the `timeline_feedback_report.v2` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report.
  """

  alias __MODULE__.Report
  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.TimelineFeedback, as: TimelineFeedbackReport

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      report_station_reservation_evidence_count: 1,
      report_station_reservation_expiration_evidence_count: 1
    ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "timeline_feedback_report.v2"},
        trust: %{
          row: [],
          report: [{:fun, &TrustBoundaries.report_boundaries(&1, :timeline_feedback)}]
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
           {"row_count", :sum_count, &Report.row_count/1},
           {"status_counts", :count_maps, &Report.field_counts(&1, "status")},
           {"feedback_kind_counts", :count_maps, &Report.field_counts(&1, "feedback_kind")},
           {"match_strategy_counts", :count_maps, &Report.field_counts(&1, "match_strategy")},
           {"activity_id_counts", :count_maps, &Report.activity_id_counts/1},
           {"scheduler_handoff_status_counts", :count_maps,
            &Report.field_counts(&1, "scheduler_handoff_status")}
         ]},
        {:put, "input_keys",
         fn reports ->
           reports
           |> Enum.flat_map(
             &(&1
               |> TimelineFeedbackReport.operational_feedback()
               |> OperationalFeedback.data_keys())
           )
           |> Enum.uniq()
           |> Enum.sort()
         end}
      ]
    }
  end
end
