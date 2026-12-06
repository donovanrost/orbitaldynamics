defmodule Orbital.Review.HandoffManifest.StrategyReview do
  @moduledoc false

  alias Orbital.Review.OperatorReview.StrategyRecommendationJson
  alias Orbital.Review.{Families.Support.JsonNormalization, HandoffManifest.ReviewTypePolicy}
  alias Orbital.Review.Families.HandoffRows
  alias Orbital.Review.OperatorReview

  def manifest_rows(review_package, starting_rank) do
    review_package
    |> Map.get("rows", [])
    |> Enum.map(fn row ->
      row
      |> JsonNormalization.stringify_keys()
      |> StrategyRecommendationJson.review_row()
    end)
    |> Enum.filter(&ReviewTypePolicy.strategy_manifest?/1)
    |> Enum.with_index(starting_rank)
    |> Enum.map(fn {row, rank} -> HandoffRows.row(row, rank) end)
  end

  def package(artifact) do
    Map.get(artifact, "operator_review_package") ||
      OperatorReview.from_strategy_artifact(artifact)
  end

  def count(review_package) do
    Map.get(review_package, "review_count") ||
      length(Map.get(review_package, "rows", []))
  end
end
