defmodule OrbitalDynamics.CampaignPlanner.ObjectiveTradeoffReportSpec.Checks do
  @moduledoc """
  Cross-field checks of `objective_tradeoff_report.v1`: counts and keys derived from the rows. Types, required fields,
  enums and model limits are derived by the spec.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]
  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]
  import Orbital.Artifact.StableIdValidation, only: [validate_stable_id_list: 3]

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")

  def validate(issues, path, report) do
    issues
    |> validate_rows("#{path}.tradeoffs", report["tradeoffs"], &validate_tradeoff/3)
    |> validate_counts(path, report)
  end

  defp validate_counts(issues, path, report) do
    tradeoffs = report |> Map.get("tradeoffs", []) |> Enum.filter(&is_map/1)

    score_term_keys =
      tradeoffs
      |> Enum.flat_map(fn row ->
        case Map.get(row, "score_terms", %{}) do
          terms when is_map(terms) -> Map.keys(terms)
          _terms -> []
        end
      end)
      |> Enum.uniq()
      |> Enum.sort()

    issues
    |> expect_field_equals(path, report, "ranking_count", length(tradeoffs))
    |> expect_field_equals(
      path,
      report,
      "score_term_keys",
      score_term_keys,
      "must equal row-derived score term keys"
    )
  end

  defp validate_tradeoff(issues, path, row) do
    issues
    |> validate_stable_id_list(path <> ".activity_ids", Map.get(row, "activity_ids", []))
    |> expect_field_equals(
      path,
      row,
      "activity_count",
      length(Map.get(row, "activity_ids", [])),
      "must equal activity_ids count"
    )
  end
end
