defmodule OrbitalDynamics.CampaignEvidence.Families.ManeuverReview.Summary do
  @moduledoc """
  The summary declaration of the `maneuver_review_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). Its reader is `Families.CommandWindow.Summary.Report`.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.CommandWindow.Summary.Report
  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "maneuver_review_report.v1"},
        trust: %{
          row: [],
          report: [{:fun, &TrustBoundaries.report_boundaries(&1, :maneuver_review)}]
        },
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"maneuver_success_feedback_count", :sum_count,
            &Report.maneuver_success_feedback_count/1},
           {"execution_uncertainty_declared_count", :sum_count,
            &Report.execution_uncertainty_count(&1, "declared")},
           {"execution_uncertainty_missing_count", :sum_count,
            &Report.execution_uncertainty_count(&1, "missing")},
           {"maneuver_id_counts", :count_maps, &Report.maneuver_id_counts/1},
           {"required_operator_action_counts", :count_maps,
            &Report.required_operator_action_counts/1}
         ]},
        {:put, "input_keys",
         &Report.input_keys(&1, fn report ->
           OperationalFeedback.maneuver_review_report_feedback(report)
         end)}
      ]
    }
  end
end
