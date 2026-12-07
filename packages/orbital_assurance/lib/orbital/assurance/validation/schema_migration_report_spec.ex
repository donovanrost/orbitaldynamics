defmodule Orbital.Assurance.Validation.SchemaMigrationReportSpec do
  @moduledoc """
  Contract of `schema_migration_report.v1` (`Orbital.Assurance.Validation.SchemaMigrationReport`).

  Shapes and vocabularies are derived; the semantic checks replay the row-derived status and
  counts and require a replacement for deprecated rows.
  """

  use Orbital.Artifact.Spec,
    contract: "schema_migration_report.v1",
    family: "schema_migration_report",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  @model_limits {Orbital.Assurance.Validation.SchemaMigrationReport, :model_limits, []}
  @row_statuses {Orbital.Assurance.ModelValidation, :capabilities, [],
                 :schema_migration_row_statuses}
  @actions {Orbital.Assurance.ModelValidation, :capabilities, [], :schema_migration_actions}
  @statuses {Orbital.Assurance.ModelValidation, :capabilities, [], :schema_migration_statuses}

  schema_contract_field()
  schema_version_field()

  field :model, :string,
    required: true,
    const: "executable_schema_migration_and_deprecation_report"

  field :source, :string, required: true, const: "orbital_dynamics.schema_registry"
  field :status, enum(@statuses), required: true
  field :compatibility_policy_version, :integer, required: true, min: 0
  field :compatible_change_rule_count, :integer, required: true, min: 0
  field :breaking_change_rule_count, :integer, required: true, min: 0
  field :contract_count, :integer, required: true, min: 0
  field :current_contract_count, :integer, required: true, min: 0
  field :deprecated_contract_count, :integer, required: true, min: 0
  field :future_contract_count, :integer, required: true, min: 0
  field :migration_row_count, :integer, required: true, min: 0
  field :deprecation_warning_count, :integer, required: true, min: 0

  field :status_counts, map_of(integer(min: 0)),
    required: true,
    keys: ["current", "deprecated", "future"]

  field :migration_action_counts, map_of(integer(min: 0)), required: true

  field :rows, list_of(:object), required: true do
    field :schema_contract, :string, required: true
    field :artifact_family, :string, required: true
    field :schema_version, :integer, required: true, min: 0
    field :status, enum(@row_statuses), required: true
    field :migration_action, enum(@actions), required: true
    field :required_field_count, :integer, required: true, min: 0
    field :optional_field_count, :integer, required: true, min: 0
    field :nested_contract_count, :integer, required: true, min: 0
    field :deprecation_warning, :string
    field :replacement_contract, :string
  end

  field :assumptions, :map, required: true

  field :model_limits, list_of(enum(@model_limits)),
    required: true,
    const: {:source, @model_limits},
    const_message: "must match schema migration report model limits"

  def semantic_checks(report, path) do
    rows = report["rows"]
    status_counts = frequencies(rows, "status")
    action_counts = frequencies(rows, "migration_action")
    deprecated = Map.get(status_counts, "deprecated", 0)
    future = Map.get(status_counts, "future", 0)

    []
    |> equal(
      path,
      report,
      "status",
      if(deprecated > 0 or future > 0, do: "review_required", else: "current")
    )
    |> equal(path, report, "contract_count", length(rows))
    |> equal(path, report, "migration_row_count", length(rows))
    |> equal(path, report, "current_contract_count", Map.get(status_counts, "current", 0))
    |> equal(path, report, "deprecated_contract_count", deprecated)
    |> equal(path, report, "future_contract_count", future)
    |> equal(path, report, "deprecation_warning_count", deprecated)
    |> expect_field_equals(
      path,
      report,
      "status_counts",
      status_counts,
      "must equal row status counts"
    )
    |> expect_field_equals(
      path,
      report,
      "migration_action_counts",
      action_counts,
      "must equal row migration-action counts"
    )
    |> row_checks(path <> ".rows", rows)
  end

  defp row_checks(issues, path, rows) do
    rows
    |> Enum.with_index()
    |> Enum.reduce(issues, fn
      {%{"status" => "deprecated"} = row, index}, acc ->
        if Map.has_key?(row, "replacement_contract") or
             row["migration_action"] == "review_deprecated_contract",
           do: acc,
           else: [
             error(
               "#{path}[#{index}].replacement_contract",
               "is required unless deprecated rows use review_deprecated_contract"
             )
             | acc
           ]

      {_row, _index}, acc ->
        acc
    end)
  end

  defp frequencies(rows, field),
    do: rows |> Enum.map(& &1[field]) |> Enum.reject(&is_nil/1) |> Enum.frequencies()

  defp equal(issues, path, report, field, expected),
    do: expect_field_equals(issues, path, report, field, expected, "must equal #{expected}")
end
