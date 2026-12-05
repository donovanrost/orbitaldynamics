defmodule OrbitalDynamics.OperatorReview.StrategyRecommendationJson do
  @moduledoc false

  # JSON-safe values for the strategy recommendation fields that branch
  # comparison rows, recommendations and strategy review rows carry into
  # review packages and Cadence imports.

  alias OrbitalDynamics.Artifact.JsonSafety

  @comparison_json_fields ~w(
    score_delta_from_recommended
    recommendation_eligibility_rank
    recommendation_hard_feasibility
    recommendation_policy_blocker
  )

  def comparison_row(%{"recommendation_eligibility_status" => _status} = row) do
    Enum.reduce(@comparison_json_fields, row, fn field, acc ->
      case Map.fetch(acc, field) do
        {:ok, value} ->
          Map.put(
            acc,
            field,
            JsonSafety.normalize_input!(value, "strategy comparison #{field}")
          )

        :error ->
          acc
      end
    end)
  end

  def comparison_row(row), do: row

  def recommendation(%{"status" => status} = recommendation)
      when status in ["recommendable", "no_recommendable_branch"] do
    Enum.reduce(~w(recommended_branch_id counterfactual), recommendation, fn field, acc ->
      case Map.fetch(acc, field) do
        {:ok, value} ->
          Map.put(
            acc,
            field,
            JsonSafety.normalize_input!(value, "strategy recommendation #{field}")
          )

        :error ->
          acc
      end
    end)
  end

  def recommendation(recommendation), do: recommendation

  def review_row(row) when is_map(row) do
    row
    |> comparison_row()
    |> normalize_review_delta()
    |> normalize_nested_comparison("source_tradeoff")
    |> normalize_nested_comparison("source_branch_comparison")
    |> normalize_nested_recommendation("source_recommendation")
  end

  defp normalize_review_delta(%{"recommendation_eligibility_status" => _status} = row) do
    case Map.fetch(row, "delta") do
      {:ok, value} ->
        Map.put(
          row,
          "delta",
          JsonSafety.normalize_input!(value, "strategy recommendation review delta")
        )

      :error ->
        row
    end
  end

  defp normalize_review_delta(row), do: row

  defp normalize_nested_comparison(row, field) do
    case Map.fetch(row, field) do
      {:ok, %{} = source} ->
        Map.put(row, field, comparison_row(source))

      _source ->
        row
    end
  end

  defp normalize_nested_recommendation(row, field) do
    case Map.fetch(row, field) do
      {:ok, %{} = source} ->
        Map.put(row, field, recommendation(source))

      _source ->
        row
    end
  end
end
