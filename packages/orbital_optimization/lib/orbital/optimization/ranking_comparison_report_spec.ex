defmodule Orbital.Optimization.RankingComparisonReportSpec do
  @moduledoc """
  Contract of `ranking_comparison_report.v1`, produced by `Orbital.Optimization.Comparison`.

  The semantic checks replay the row-derived counts and rank/value deltas.
  """

  use Orbital.Artifact.Spec,
    contract: "ranking_comparison_report.v1",
    family: "ranking_comparison_report",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  alias Orbital.Artifact.CollectionAggregation

  @model_limits {Orbital.Optimization.Comparison, :ranking_comparison_model_limits, []}

  schema_contract_field()
  field :model, :string, required: true, const: "scenario_ranking_pairwise_delta"
  field :source, :string, required: true
  field :objective, :string, required: true
  field :left_label, :string, required: true
  field :right_label, :string, required: true
  field :left_count, :integer, required: true, min: 0
  field :right_count, :integer, required: true, min: 0
  field :matched_count, :integer, required: true, min: 0
  field :left_only_count, :integer, required: true, min: 0
  field :right_only_count, :integer, required: true, min: 0
  field :row_count, :integer, required: true, min: 0

  field :winner, :object, required: true do
    field :left_scenario_id, :stable_id, required: true, nullable: true
    field :right_scenario_id, :stable_id, required: true, nullable: true
    field :changed, :boolean, required: true
  end

  field :rows, list_of(:object), required: true do
    field :scenario_id, :stable_id, required: true
    field :status, enum(["matched", "left_only", "right_only"]), required: true
    field :left_rank, :integer, required: true, nullable: true
    field :right_rank, :integer, required: true, nullable: true
    field :rank_delta, :integer, required: true, nullable: true
    field :left_value, :number, required: true, nullable: true
    field :right_value, :number, required: true, nullable: true
    field :value_delta, :number, required: true, nullable: true
  end

  field :assumptions, :map, required: true

  field :model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match ranking comparison model limits"

  field :objective_direction, :string

  def semantic_checks(report, path) do
    rows = report["rows"]

    []
    |> equal(path, report, "row_count", length(rows))
    |> equal(path, report, "matched_count", Enum.count(rows, &(&1["status"] == "matched")))
    |> equal(path, report, "left_only_count", Enum.count(rows, &(&1["status"] == "left_only")))
    |> equal(path, report, "right_only_count", Enum.count(rows, &(&1["status"] == "right_only")))
    |> equal(
      path,
      report,
      "left_count",
      Enum.count(rows, &(&1["status"] in ["matched", "left_only"]))
    )
    |> equal(
      path,
      report,
      "right_count",
      Enum.count(rows, &(&1["status"] in ["matched", "right_only"]))
    )
    |> row_checks(path, rows)
  end

  defp row_checks(issues, path, rows) do
    rows
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {row, index}, acc ->
      row_path = "#{path}.rows[#{index}]"

      acc
      |> expect_field_equals(
        row_path,
        row,
        "rank_delta",
        CollectionAggregation.numeric_delta(row["left_rank"], row["right_rank"]),
        "must equal left_rank minus right_rank"
      )
      |> expect_field_equals(
        row_path,
        row,
        "value_delta",
        CollectionAggregation.numeric_delta(row["right_value"], row["left_value"]),
        "must equal right_value minus left_value"
      )
    end)
  end

  defp equal(issues, path, report, field, expected),
    do: expect_field_equals(issues, path, report, field, expected, "must equal #{expected}")
end
