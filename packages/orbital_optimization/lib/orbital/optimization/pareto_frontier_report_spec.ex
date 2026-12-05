defmodule Orbital.Optimization.ParetoFrontierReportSpec do
  @moduledoc """
  Contract of `pareto_frontier_report.v1`, produced by `Orbital.Optimization.Comparison`.

  Declarative fields derive the validator and the exported JSON Schema; the semantic checks
  replay the row-derived counts and identifier lists.
  """

  use Orbital.Artifact.Spec,
    contract: "pareto_frontier_report.v1",
    family: "pareto_frontier_report",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  @model_limits {Orbital.Optimization.Comparison, :pareto_frontier_model_limits, []}

  schema_contract_field()
  field :model, :string, required: true, const: "objective_vector_pareto_frontier"
  field :source, :string, required: true
  field :alternative_count, :integer, required: true, min: 0
  field :objective_count, :integer, required: true, min: 0
  field :frontier_count, :integer, required: true, min: 0
  field :dominated_count, :integer, required: true, min: 0
  field :frontier_ids, list_of(:stable_id), required: true
  field :dominated_ids, list_of(:stable_id), required: true
  field :objective_directions, :map, required: true, schema: %{"additionalProperties" => true}

  field :rows, list_of(:object), required: true do
    field :id, :stable_id, required: true
    field :scenario_id, :stable_id, required: true
    field :objective_values, map_of(:number), required: true
    field :objective_keys, list_of(:string), required: true
    field :frontier, :boolean, required: true
    field :dominated_by_ids, list_of(:stable_id), required: true
    field :dominates_ids, list_of(:stable_id), required: true
  end

  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match Pareto frontier model limits"

  def semantic_checks(report, path) do
    rows = report["rows"]
    frontier_ids = rows |> Enum.filter(&(&1["frontier"] == true)) |> ids()
    dominated_ids = rows |> Enum.reject(&(&1["frontier"] == true)) |> ids()

    []
    |> equal(path, report, "alternative_count", length(rows))
    |> equal(path, report, "frontier_count", length(frontier_ids))
    |> equal(path, report, "dominated_count", length(dominated_ids))
    |> equal(path, report, "objective_count", map_size(report["objective_directions"]))
    |> expect_field_equals(
      path,
      report,
      "frontier_ids",
      frontier_ids,
      "must equal row-derived frontier IDs"
    )
    |> expect_field_equals(
      path,
      report,
      "dominated_ids",
      dominated_ids,
      "must equal row-derived dominated IDs"
    )
    |> row_checks(path, rows)
  end

  defp row_checks(issues, path, rows) do
    rows
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {row, index}, acc ->
      expect_field_equals(
        acc,
        "#{path}.rows[#{index}]",
        row,
        "objective_keys",
        row["objective_values"] |> Map.keys() |> Enum.sort(),
        "must equal objective_values keys"
      )
    end)
  end

  defp ids(rows), do: rows |> Enum.map(& &1["id"]) |> Enum.sort()

  defp equal(issues, path, report, field, expected),
    do: expect_field_equals(issues, path, report, field, expected, "must equal #{expected}")
end
