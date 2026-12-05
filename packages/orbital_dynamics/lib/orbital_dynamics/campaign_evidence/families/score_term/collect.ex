defmodule OrbitalDynamics.CampaignEvidence.Families.ScoreTerm.Collect do
  @moduledoc """
  Score term reports (`score_term_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["score_term_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "score_term_report.v1"]}]}],
        review: %{
          type: "score_term_review",
          action: "review_score_term",
          rows_key: "source_score_term",
          embedded: ["source_score_term"],
          defaults: [
            {"id", ["term_id", "subject_id", "id"]},
            {"term_key", ["term_key", "score_term_key"]},
            {"value", ["value", "score_term_value"]}
          ],
          row: &score_term_row/1,
          report: %{
            fields: %{
              "schema_contract" => "score_term_report.v1",
              "model" => "preserved_score_term_rows",
              "assumptions" => %{
                "candidate_refresh_replay" =>
                  "only explicitly routed gap-like score terms become refresh objectives"
              }
            },
            extra: &extra/2
          }
        }
      },
      planner: %{keys: keys, fallback: [hd(keys)]}
    }
  end

  defp score_term_row(row), do: if(score_term_key(row) not in [nil, ""], do: row)

  defp score_term_key(row),
    do: row["term_key"] || row["score_term_key"] || row["metric"] || row["name"] || row["key"]

  defp extra(rows, source) do
    keys =
      rows
      |> Enum.map(&score_term_key/1)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.uniq()
      |> Enum.sort()

    %{"source" => %{"artifact_source" => source}, "score_term_keys" => keys}
  end
end
