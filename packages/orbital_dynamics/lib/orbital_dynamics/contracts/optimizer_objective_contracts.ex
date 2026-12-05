defmodule OrbitalDynamics.Contracts.OptimizerObjectiveContracts do
  @moduledoc false

  import Orbital.Artifact.CollectionValidation,
    only: [validate_rows: 4]

  import Orbital.Artifact.StableIdValidation,
    only: [
      validate_optional_stable_ids: 4,
      validate_stable_ids: 4
    ]

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      expect_equal: 5,
      expect_field_equals: 6,
      expect_non_negative_integer: 4,
      expect_one_of: 5,
      expect_optional_integer: 4,
      expect_optional_number: 4,
      expect_optional_type: 5,
      expect_type: 5,
      require_fields: 4,
      validate_optional_exact_model_limits: 5,
      validate_string_list_items: 4
    ]

  alias Orbital.Artifact.CollectionAggregation

  def validate_ranking_comparison_report(issues, path, report) do
    issues
    |> expect_equal(path, report, "schema_contract", "ranking_comparison_report.v1")
    |> expect_equal(path, report, "model", "scenario_ranking_pairwise_delta")
    |> expect_type(path, report, "source", :binary)
    |> expect_type(path, report, "objective", :binary)
    |> expect_optional_type(path, report, "objective_direction", :binary)
    |> expect_type(path, report, "left_label", :binary)
    |> expect_type(path, report, "right_label", :binary)
    |> expect_non_negative_integer(path, report, "left_count")
    |> expect_non_negative_integer(path, report, "right_count")
    |> expect_non_negative_integer(path, report, "matched_count")
    |> expect_non_negative_integer(path, report, "left_only_count")
    |> expect_non_negative_integer(path, report, "right_only_count")
    |> expect_non_negative_integer(path, report, "row_count")
    |> expect_optional_type(path, report, "model_limits", :list)
    |> validate_string_list_items(path, report, "model_limits")
    |> validate_optional_exact_model_limits(
      path,
      report,
      ranking_comparison_model_limits(),
      "must match ranking comparison model limits"
    )
    |> expect_type(path, report, "winner", :map)
    |> validate_ranking_comparison_winner(
      path <> ".winner",
      Map.get(report, "winner", %{})
    )
    |> expect_type(path, report, "rows", :list)
    |> expect_type(path, report, "assumptions", :map)
    |> validate_rows(
      "#{path}.rows",
      Map.get(report, "rows", []),
      fn acc, row_path, row -> validate_ranking_comparison_row(acc, row_path, row) end
    )
    |> validate_ranking_comparison_report_counts(path, report)
  end

  defp validate_ranking_comparison_report_counts(issues, path, report) do
    rows =
      report
      |> Map.get("rows", [])
      |> Enum.filter(&is_map/1)

    issues
    |> expect_field_equals(path, report, "row_count", length(rows))
    |> expect_field_equals(
      path,
      report,
      "matched_count",
      Enum.count(rows, &(&1["status"] == "matched"))
    )
    |> expect_field_equals(
      path,
      report,
      "left_only_count",
      Enum.count(rows, &(&1["status"] == "left_only"))
    )
    |> expect_field_equals(
      path,
      report,
      "right_only_count",
      Enum.count(rows, &(&1["status"] == "right_only"))
    )
    |> expect_field_equals(
      path,
      report,
      "left_count",
      Enum.count(rows, &(&1["status"] in ["matched", "left_only"]))
    )
    |> expect_field_equals(
      path,
      report,
      "right_count",
      Enum.count(rows, &(&1["status"] in ["matched", "right_only"]))
    )
  end

  defp validate_ranking_comparison_winner(issues, path, winner) do
    issues
    |> require_fields(path, winner, [
      "left_scenario_id",
      "right_scenario_id",
      "changed"
    ])
    |> validate_optional_stable_ids(path, winner, [
      "left_scenario_id",
      "right_scenario_id"
    ])
    |> expect_optional_type(path, winner, "left_scenario_id", :binary)
    |> expect_optional_type(path, winner, "right_scenario_id", :binary)
    |> expect_type(path, winner, "changed", :boolean)
  end

  defp validate_ranking_comparison_row(issues, path, row) do
    issues
    |> require_fields(path, row, [
      "scenario_id",
      "status",
      "left_rank",
      "right_rank",
      "rank_delta",
      "left_value",
      "right_value",
      "value_delta"
    ])
    |> validate_stable_ids(path, row, ["scenario_id"])
    |> expect_one_of(path, row, "status", ["matched", "left_only", "right_only"])
    |> expect_optional_integer(path, row, "left_rank")
    |> expect_optional_integer(path, row, "right_rank")
    |> expect_optional_integer(path, row, "rank_delta")
    |> expect_optional_number(path, row, "left_value")
    |> expect_optional_number(path, row, "right_value")
    |> expect_optional_number(path, row, "value_delta")
    |> expect_field_equals(
      path,
      row,
      "rank_delta",
      numeric_delta(Map.get(row, "left_rank"), Map.get(row, "right_rank")),
      "must equal left_rank minus right_rank"
    )
    |> expect_field_equals(
      path,
      row,
      "value_delta",
      numeric_delta(Map.get(row, "right_value"), Map.get(row, "left_value")),
      "must equal right_value minus left_value"
    )
  end

  defp ranking_comparison_model_limits,
    do: Orbital.Optimization.Comparison.ranking_comparison_model_limits()

  defp numeric_delta(left, right), do: CollectionAggregation.numeric_delta(left, right)

  defp expect_field_equals(issues, path, map, field, nil),
    do: expect_field_equals(issues, path, map, field, nil, nil)

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")
end
