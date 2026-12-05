defmodule OrbitalDynamics.CampaignEvidence.Families.ObjectiveTradeoff.Summary do
  @moduledoc """
  The summary declaration of the `objective_tradeoff_report.v1` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.SourceRows
  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.ObjectiveTradeoff

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "objective_tradeoff_report.v1"},
        trust: {:report, [{:fun, &row_trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &length(ObjectiveTradeoff.report_rows(&1))}
         ] ++
           for(
             {field, gap?} <- [
               {"downlink_gap_row_count", &ObjectiveTradeoff.downlink_gap?/1},
               {"target_gap_row_count", &ObjectiveTradeoff.target_gap?/1},
               {"collection_latency_gap_row_count", &ObjectiveTradeoff.collection_latency_gap?/1}
             ],
             do: {field, :sum_count, &count_rows(&1, gap?)}
           ) ++
           SourceRows.identity_fields(
             &ObjectiveTradeoff.report_rows/1,
             &ObjectiveTradeoff.station_id/1,
             &ObjectiveTradeoff.source_activity_ids/1
           )}
      ]
    }
  end

  defp count_rows(report, predicate),
    do: report |> ObjectiveTradeoff.report_rows() |> Enum.count(predicate)

  defp row_trust_boundaries(report) do
    report
    |> ObjectiveTradeoff.report_rows()
    |> SourceRows.trust_boundaries(report, &ObjectiveTradeoff.trust_boundary/1)
  end
end
