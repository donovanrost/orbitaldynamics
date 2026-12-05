defmodule OrbitalDynamics.Contracts.BranchComparisonReportContracts do
  @moduledoc false

  alias OrbitalDynamics.Contracts.BranchComparisonRowContracts

  import Orbital.Artifact.CollectionValidation,
    only: [validate_rows: 4]

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      error: 2,
      expect_equal: 5,
      expect_field_equals: 6,
      expect_non_negative_integer: 4,
      expect_optional_type: 5,
      expect_type: 5,
      validate_string_list_items: 4
    ]

  import Orbital.Artifact.StableIdValidation,
    only: [
      validate_optional_stable_id_list: 4,
      validate_optional_stable_ids: 4
    ]

  def validate(issues, path, report) do
    {issues, report} =
      Orbital.Artifact.CollectionValidation.sanitize_list_field(
        issues,
        path,
        report,
        "rows"
      )

    issues
    |> expect_equal(path, report, "schema_contract", "branch_comparison_report.v1")
    |> expect_equal(
      path,
      report,
      "model",
      "deterministic_strategy_branch_score_comparison"
    )
    |> expect_equal(path, report, "source", "campaign_strategy.branches")
    |> expect_non_negative_integer(path, report, "branch_count")
    |> validate_optional_stable_ids(path, report, ["recommended_branch_id"])
    |> expect_optional_type(path, report, "recommendation_eligibility_mode", :binary)
    |> expect_optional_type(path, report, "recommendation_status", :binary)
    |> expect_optional_type(path, report, "eligible_ranked_branch_ids", :list)
    |> validate_optional_stable_id_list(path, report, "eligible_ranked_branch_ids")
    |> expect_optional_type(path, report, "model_limits", :list)
    |> validate_string_list_items(path, report, "model_limits")
    |> validate_model_limits(path, report)
    |> expect_type(path, report, "rows", :list)
    |> expect_type(path, report, "assumptions", :map)
    |> validate_counts(path, report)
    |> validate_rows(
      path <> ".rows",
      Map.get(report, "rows", []),
      &BranchComparisonRowContracts.validate_row/3
    )
  end

  defp validate_model_limits(issues, path, report) do
    case Map.get(report, "model_limits") do
      nil ->
        issues

      limits when is_list(limits) ->
        if limits == OrbitalDynamics.CampaignPlanner.branch_comparison_model_limits() do
          issues
        else
          [
            error(path <> ".model_limits", "must match branch comparison model limits")
            | issues
          ]
        end

      _limits ->
        issues
    end
  end

  defp validate_counts(issues, path, report) do
    rows =
      report
      |> Map.get("rows", [])
      |> Enum.filter(&is_map/1)

    recommended_branch_id = Map.get(report, "recommended_branch_id")

    selected_rows =
      Enum.filter(rows, &(&1["selected"] == true))

    selected_branch_ids =
      Enum.map(selected_rows, &Map.get(&1, "branch_id"))

    no_recommendable? =
      recommended_branch_id in [nil, :null] and
        report["recommendation_eligibility_mode"] == "hard" and
        report["recommendation_status"] == "no_recommendable_branch"

    expected_selected_branch_ids =
      if no_recommendable?, do: [], else: [recommended_branch_id]

    issues
    |> expect_field_equals(path, report, "branch_count", length(rows))
    |> expect_recommended_branch_row(path, recommended_branch_id, rows)
    |> expect_selected_branch_count(path, selected_rows, no_recommendable?)
    |> validate_score_deltas(path, rows, recommended_branch_id)
    |> expect_field_equals(
      path,
      %{"selected_branch_ids" => selected_branch_ids},
      "selected_branch_ids",
      expected_selected_branch_ids,
      "must select exactly the recommended_branch_id"
    )
  end

  defp validate_score_deltas(issues, _path, _rows, recommended_branch_id)
       when recommended_branch_id in [nil, :null],
       do: issues

  defp validate_score_deltas(issues, path, rows, recommended_branch_id) do
    recommended_score =
      rows
      |> Enum.find(&(&1["branch_id"] == recommended_branch_id))
      |> case do
        %{} = row -> Map.get(row, "score")
        _row -> nil
      end

    if is_number(recommended_score) do
      rows
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {row, index}, acc ->
        score = Map.get(row, "score")
        delta = Map.get(row, "score_delta_from_recommended")

        if is_number(score) and is_number(delta) and
             abs(delta - (score - recommended_score)) > 1.0e-9 do
          [
            error(
              "#{path}.rows[#{index}].score_delta_from_recommended",
              "must equal row score minus recommended branch score"
            )
            | acc
          ]
        else
          acc
        end
      end)
    else
      issues
    end
  end

  defp expect_recommended_branch_row(issues, _path, value, _rows) when value in [nil, :null],
    do: issues

  defp expect_recommended_branch_row(issues, path, recommended_branch_id, rows) do
    if Enum.any?(rows, &(&1["branch_id"] == recommended_branch_id)) do
      issues
    else
      [
        error(path <> ".recommended_branch_id", "must match a branch comparison row")
        | issues
      ]
    end
  end

  defp expect_selected_branch_count(issues, path, selected_rows, no_recommendable?) do
    expected_count = if no_recommendable?, do: 0, else: 1

    if length(selected_rows) == expected_count do
      issues
    else
      [
        error(
          path <> ".rows",
          "must contain #{expected_count} selected branch rows for the recommendation status"
        )
        | issues
      ]
    end
  end

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")
end
