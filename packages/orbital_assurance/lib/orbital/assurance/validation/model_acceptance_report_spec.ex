defmodule Orbital.Assurance.Validation.ModelAcceptanceReportSpec do
  @moduledoc """
  Contract of `model_acceptance_report.v1` (`Orbital.Assurance.Validation.ModelAcceptanceReport`).

  Shapes and vocabularies are derived; the semantic checks replay the row-derived status,
  counts and groupings the report carries.
  """

  use Orbital.Artifact.Spec,
    contract: "model_acceptance_report.v1",
    family: "model_acceptance_report",
    version: 1,
    nested_contracts: ["validation_record.v1"]

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6, error: 2]

  alias Orbital.Assurance.ModelValidation
  alias Orbital.Assurance.ModelValidation.RecordSpec

  @intended_uses {ModelValidation, :capabilities, [], :intended_uses}
  @statuses {ModelValidation, :capabilities, [], :acceptance_statuses}
  @row_statuses {ModelValidation, :capabilities, [], :row_statuses}
  @model_limits {ModelValidation, :capabilities, [], :known_limits}

  schema_contract_field()
  schema_version_field()
  field :model, :string, required: true, const: "registry_model_acceptance_classifier"
  field :report_id, :stable_id, required: true
  field :intended_use, enum(@intended_uses), required: true
  field :status, enum(@statuses), required: true
  field :model_count, :integer, required: true, min: 0
  field :accepted_count, :integer, required: true, min: 0
  field :review_required_count, :integer, required: true, min: 0
  field :blocked_count, :integer, required: true, min: 0
  field :unknown_model_count, :integer, required: true, min: 0
  field :validation_level_counts, map_of(integer(min: 0)), required: true
  field :records, list_of(nested(RecordSpec)), required: true

  field :rows, list_of(:object), required: true do
    field :id, :stable_id, required: true
    field :rank, :integer, required: true, min: 0
    field :model_id, :stable_id, required: true
    field :validation_level, :string, required: true
    field :status, enum(@row_statuses), required: true
    field :reason, :string, required: true
    field :implementation, :string
    field :validation_record, nested(RecordSpec)
  end

  field :assumptions, :map, required: true

  field :model_limits, list_of(enum(@model_limits)),
    required: true,
    const: {:source, {ModelValidation, :capabilities, []}, :known_limits},
    const_message: "must match model acceptance report model limits"

  field :status_counts, map_of(integer(min: 0)), keys: ["accepted", "review_required", "blocked"]
  field :model_ids_by_status, map_of(list_of(:stable_id))
  field :model_ids_by_validation_level, map_of(list_of(:stable_id))
  field :model_ids_by_intended_use, map_of(list_of(:stable_id))

  def semantic_checks(report, path) do
    rows = report["rows"]

    []
    |> record_id_checks(path, report)
    |> assumption_checks(path, report, rows)
    |> equal(
      path,
      report,
      "model_ids_by_status",
      model_ids_by(rows, "status"),
      "must match model IDs grouped by row status"
    )
    |> equal(
      path,
      report,
      "model_ids_by_validation_level",
      model_ids_by(rows, "validation_level"),
      "must match model IDs grouped by validation level"
    )
    |> equal(
      path,
      report,
      "model_ids_by_intended_use",
      %{to_string(report["intended_use"]) => model_ids(rows)},
      "must match model IDs grouped by intended use"
    )
    |> equal(
      path,
      report,
      "status",
      report_status(rows),
      "must match row-derived model acceptance status"
    )
    |> equal(path, report, "model_count", length(rows))
    |> equal(path, report, "accepted_count", status_count(rows, "accepted"))
    |> equal(path, report, "review_required_count", status_count(rows, "review_required"))
    |> equal(path, report, "blocked_count", status_count(rows, "blocked"))
    |> equal(
      path,
      report,
      "unknown_model_count",
      Enum.count(rows, &(&1["validation_level"] == "unknown"))
    )
    |> equal(
      path,
      report,
      "status_counts",
      frequencies(rows, "status"),
      "must match row-derived status_counts"
    )
    |> equal(
      path,
      report,
      "validation_level_counts",
      frequencies(rows, "validation_level"),
      "must match row-derived validation_level_counts"
    )
  end

  defp record_id_checks(issues, path, report) do
    record_ids = for record <- report["records"], id = record["id"], do: id

    row_record_ids =
      for row <- report["rows"], id = get_in(row, ["validation_record", "id"]), do: id

    if record_ids == row_record_ids,
      do: issues,
      else: [error(path <> ".records", "must match row validation_record IDs") | issues]
  end

  defp assumption_checks(issues, path, report, rows) do
    assumptions = report["assumptions"]

    issues
    |> expect_field_equals(
      path <> ".assumptions",
      assumptions,
      "intended_use",
      report["intended_use"],
      "must match report intended_use"
    )
    |> expect_field_equals(
      path <> ".assumptions",
      assumptions,
      "input_model_ids",
      model_ids(rows),
      "must match row model IDs"
    )
  end

  defp report_status(rows) do
    cond do
      status_count(rows, "blocked") > 0 -> "blocked"
      status_count(rows, "review_required") > 0 -> "review_required"
      true -> "accepted_for_use"
    end
  end

  defp status_count(rows, status), do: Enum.count(rows, &(&1["status"] == status))

  defp model_ids(rows), do: for(row <- rows, id = row["model_id"], do: id)

  defp model_ids_by(rows, field) do
    rows
    |> Enum.group_by(&(&1[field] || "unknown"), & &1["model_id"])
    |> Map.new(fn {value, ids} -> {to_string(value), Enum.reject(ids, &is_nil/1)} end)
  end

  defp frequencies(rows, field),
    do: rows |> Enum.map(& &1[field]) |> Enum.reject(&is_nil/1) |> Enum.frequencies()

  defp equal(issues, path, report, field, expected, message \\ nil),
    do:
      expect_field_equals(
        issues,
        path,
        report,
        field,
        expected,
        message || "must equal #{expected}"
      )
end
