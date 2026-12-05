defmodule OrbitalDynamics.CampaignEvidence.Families.Constraint.Summary do
  @moduledoc """
  The summary declaration of the `constraint_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). Row values are read the way constraint source objectives read
  them.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate
  alias OrbitalDynamics.CampaignEvidence.Families.SourceRows
  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.Constraint, as: Objectives

  # {summary field, source objective reader}; `{:each, reader}` counts every value of a
  # reader returning a list.
  @row_value_counts [
    {"ground_station_counts", &Objectives.station_id/1},
    {"constraint_metric_counts", &Objectives.metric/1},
    {"constraint_id_counts", &Objectives.id/1},
    {"source_activity_id_counts", {:each, &Objectives.source_activity_ids/1}},
    {"constraint_resource_counts", &Objectives.resource_id/1},
    {"constraint_spacecraft_counts", &Objectives.spacecraft_id/1}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "constraint_report.v1"},
        trust: {:report, [{:fun, &row_trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &length(rows(&1))},
           {"downlink_gap_row_count", :sum_count, &count_rows(&1, :downlink_gap?)},
           {"resource_margin_row_count", :sum_count, &count_rows(&1, :resource_margin_gap?)},
           {"status_counts", :count_maps, {:rows_token, "status"}}
         ] ++
           for(
             {field, read} <- @row_value_counts,
             do: {field, :count_maps, &row_value_counts(&1, read)}
           )}
      ]
    }
  end

  defp rows(report), do: Map.get(report, "rows", [])

  # Rows inherit the report's trust boundary when they declare none.
  defp row_trust_boundaries(%{"rows" => rows} = report) when is_list(rows),
    do: SourceRows.trust_boundaries(rows, report, &Objectives.trust_boundary/1)

  defp row_trust_boundaries(_report), do: []

  # Rows the source objectives consider a downlink gap or resource margin gap.
  defp count_rows(report, gap?),
    do: report |> rows() |> Enum.count(&apply(Objectives, gap?, [Encoding.encode_value(&1)]))

  defp row_value_counts(report, {:each, read}) do
    report
    |> rows()
    |> Enum.flat_map(&(&1 |> Encoding.encode_value() |> read.() |> Kernel.||([])))
    |> Aggregate.token_frequencies()
  end

  defp row_value_counts(report, read),
    do:
      report
      |> rows()
      |> Enum.map(&(&1 |> Encoding.encode_value() |> read.()))
      |> Aggregate.token_frequencies()
end
