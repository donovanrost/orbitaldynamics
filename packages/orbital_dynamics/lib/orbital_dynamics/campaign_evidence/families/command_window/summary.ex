defmodule OrbitalDynamics.CampaignEvidence.Families.CommandWindow.Summary do
  @moduledoc """
  The summary declaration of the `command_window_report.v2` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report; the `maneuver_review` family
  shares it.
  """

  alias __MODULE__.Report
  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "command_window_report.v2"},
        trust: %{
          row: [],
          report: [{:fun, &TrustBoundaries.report_boundaries(&1, :command_window)}]
        },
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"command_feedback_count", :sum_count, &Report.command_feedback_count/1},
           {"required_operator_action_counts", :count_maps,
            &Report.required_operator_action_counts/1},
           {"direction_counts", :count_maps, &Report.direction_counts/1},
           {"activity_ids_by_direction", :string_lists, &Report.activity_ids_by_direction/1},
           {"window_ids_by_direction", :string_lists, &Report.window_ids_by_direction/1}
         ]},
        {:put, "input_keys",
         &Report.input_keys(&1, fn report ->
           OperationalFeedback.command_window_report_feedback(report)
         end)},
        {:routes, "direction_routing",
         [
           {"activity_count", "direction_counts", nil},
           {"activity_ids", "activity_ids_by_direction", []},
           {"window_ids", "window_ids_by_direction", []}
         ], []}
      ]
    }
  end
end
