defmodule OrbitalDynamics.CampaignPlanner.ScoreTermReportSpec.Checks do
  @moduledoc """
  Cross-field checks of `score_term_report.v1`: counts and keys derived from the rows. Types, required fields,
  enums and model limits are derived by the spec.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")

  def validate(issues, path, report) do
    rows = report |> Map.get("rows", []) |> Enum.filter(&is_map/1)

    score_term_keys =
      rows
      |> Enum.map(&Map.get(&1, "term_key"))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.sort()

    issues
    |> expect_field_equals(path, report, "row_count", length(rows))
    |> expect_field_equals(
      path,
      report,
      "score_term_keys",
      score_term_keys,
      "must equal row-derived score_term_keys"
    )
  end
end
