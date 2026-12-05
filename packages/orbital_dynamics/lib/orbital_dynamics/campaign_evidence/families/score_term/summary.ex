defmodule OrbitalDynamics.CampaignEvidence.Families.ScoreTerm.Summary do
  @moduledoc """
  The summary declaration of the `score_term_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`).
  """

  alias Orbital.Lineage.Aggregate
  alias OrbitalDynamics.CampaignEvidence.Families.SourceRows
  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.ScoreTerm

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "score_term_report.v1"},
        trust: {:report, [{:fun, &row_trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &length(rows(&1))},
           {"term_key_counts", :count_maps,
            &(&1
              |> rows()
              |> Enum.map(fn row -> ScoreTerm.key(row) end)
              |> Aggregate.token_frequencies())}
         ] ++
           for(
             {field, gap?} <- [
               {"downlink_gap_row_count", &ScoreTerm.downlink_gap?/1},
               {"target_gap_row_count", &ScoreTerm.target_gap?/1},
               {"collection_latency_gap_row_count", &ScoreTerm.collection_latency_gap?/1}
             ],
             do: {field, :sum_count, &count_rows(&1, gap?)}
           ) ++
           SourceRows.identity_fields(
             &rows/1,
             &ScoreTerm.station_id/1,
             &ScoreTerm.source_activity_ids/1
           )}
      ]
    }
  end

  defp rows(report), do: Map.get(report, "rows", [])

  defp count_rows(report, term_predicate) do
    report
    |> rows()
    |> Enum.count(&(&1 |> ScoreTerm.key() |> Aggregate.token() |> term_predicate.()))
  end

  defp row_trust_boundaries(%{"rows" => rows} = report) when is_list(rows),
    do: SourceRows.trust_boundaries(rows, report, &ScoreTerm.trust_boundary/1)

  defp row_trust_boundaries(_report), do: []
end
