defmodule OrbitalDynamics.CampaignEvidence.Families.ObjectiveTradeoff.Collect do
  @moduledoc """
  Objective tradeoff reports (`objective_tradeoff_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["objective_tradeoff_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [{:list, ["tradeoffs", "rows"]}, {:contract, [nil, "objective_tradeoff_report.v1"]}]}
           ]}
        ],
        review: %{
          type: "objective_tradeoff_review",
          action: "review_objective_tradeoff",
          rows_key: "source_objective_tradeoff",
          embedded: ["source_objective_tradeoff"],
          defaults: [
            {"id", ["tradeoff_id", "subject_id", "id"]},
            {"scenario_id", ["scenario_id"]},
            {"score", ["score"]},
            {"score_delta_from_selected", ["score_delta_from_selected"]},
            {"score_terms", ["score_terms"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "objective_tradeoff_report.v1",
              "model" => "preserved_objective_tradeoff_rows",
              "objective" => "preserved branch objective tradeoff replay",
              "assumptions" => %{
                "candidate_refresh_replay" =>
                  "only explicitly routed gap-like tradeoff rows become refresh objectives"
              }
            },
            rows: {"tradeoffs", "ranking_count"},
            extra: &extra/2
          }
        }
      },
      planner: %{keys: keys, fallback: [hd(keys)]}
    }
  end

  defp extra(rows, source) do
    keys =
      rows
      |> Enum.flat_map(fn row ->
        case Map.get(row, "score_terms") do
          %{} = score_terms -> Map.keys(score_terms)
          _score_terms -> []
        end
      end)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.uniq()
      |> Enum.sort()

    %{"source" => %{"artifact_source" => source}, "score_term_keys" => keys}
  end
end
