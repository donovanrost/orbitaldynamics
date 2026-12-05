defmodule Orbital.Assurance.Validation.SafetyCaseSummarySpec do
  @moduledoc """
  Contract of `validation_safety_case_summary.v1` (`Orbital.Assurance.Validation.SafetyCaseSummary`).

  Shapes and vocabularies are derived. The semantic checks replay the evidence-derived status,
  counts and groupings of the summary and the per-evidence count roll-ups.
  """

  use Orbital.Artifact.Spec,
    contract: "validation_safety_case_summary.v1",
    family: "validation_safety_case_summary",
    version: 1,
    nested_contracts: [
      "model_acceptance_report.v1",
      "operational_readiness_report.v1",
      "quality_gate_report.v1",
      "schema_validation_report.v1",
      "schema_validation_batch_report.v1",
      "validation_reference_fixture_report.v1"
    ]

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  alias Orbital.Assurance.ModelValidation

  @statuses {ModelValidation, :capabilities, [], :safety_case_statuses}
  @model_limits {ModelValidation, :capabilities, [], :known_limits}

  @count_fields [
    "model_accepted_count",
    "model_review_required_count",
    "model_blocked_count",
    "unknown_model_count",
    "readiness_review_required_count",
    "readiness_blocked_count",
    "ready_for_import_count",
    "quality_gate_review_count",
    "quality_gate_blocked_count",
    "schema_error_count",
    "schema_warning_count",
    "schema_validation_report_count",
    "schema_validation_failed_report_count",
    "fixture_passed_count",
    "fixture_failed_count"
  ]

  @doc "The roll-up count fields shared by the summary and its evidence rows."
  def count_fields, do: @count_fields

  schema_contract_field()
  field :schema_version, :integer, required: true, min: 0
  field :model, :string, required: true, const: "artifact_only_validation_safety_case_summary"
  field :source, :string, required: true
  field :summary_id, :stable_id, required: true
  field :status, enum(@statuses), required: true
  field :evidence_count, :integer, required: true, min: 0
  field :blocked_evidence_count, :integer, required: true, min: 0
  field :review_required_evidence_count, :integer, required: true, min: 0
  field :accepted_evidence_count, :integer, required: true, min: 0
  field :assumptions, :map, required: true

  field :model_limits, list_of(enum(@model_limits)),
    required: true,
    const: {:source, {ModelValidation, :capabilities, []}, :known_limits},
    const_message: "must match validation safety case summary model limits",
    const: [
      "acceptance is evidence-based and not flight certification",
      "unknown models are blocked until registered validation evidence exists",
      "operational import acceptance remains artifact-only and requires downstream operator policy"
    ]

  field :case_id, :stable_id
  field :input_contracts, list_of(:string)
  field :evidence_status_counts, map_of(integer(min: 0))
  field :evidence_refs_by_status, map_of(list_of(:stable_id))
  field :evidence_refs_by_contract, map_of(list_of(:stable_id))
  field :model_accepted_count, :integer, min: 0
  field :model_review_required_count, :integer, min: 0
  field :model_blocked_count, :integer, min: 0
  field :unknown_model_count, :integer, min: 0
  field :readiness_review_required_count, :integer, min: 0
  field :readiness_blocked_count, :integer, min: 0
  field :ready_for_import_count, :integer, min: 0
  field :quality_gate_review_count, :integer, min: 0
  field :quality_gate_blocked_count, :integer, min: 0
  field :schema_error_count, :integer, min: 0
  field :schema_warning_count, :integer, min: 0
  field :schema_validation_report_count, :integer, min: 0
  field :schema_validation_failed_report_count, :integer, min: 0
  field :fixture_passed_count, :integer, min: 0
  field :fixture_failed_count, :integer, min: 0

  field :evidence, list_of(:object) do
    field :schema_contract, :string, required: true
    field :status, enum(@statuses), required: true
    field :rank, :integer, required: true, min: 0
    field :evidence_ref, :stable_id, required: true
    field :artifact_path, :string
    field :status_counts, map_of(integer(min: 0))
    field :model_ids_by_status, map_of(list_of(:stable_id))
    field :model_ids_by_validation_level, map_of(list_of(:stable_id))
    field :model_ids_by_intended_use, map_of(list_of(:stable_id))
    field :fixture_failed_count, :integer, min: 0
    field :fixture_passed_count, :integer, min: 0
    field :import_classification, :string
    field :input_dir, :string
    field :intended_use, :string
    field :model_accepted_count, :integer, min: 0
    field :model_blocked_count, :integer, min: 0
    field :model_review_required_count, :integer, min: 0
    field :quality_gate_blocked_count, :integer, min: 0
    field :quality_gate_review_count, :integer, min: 0
    field :readiness_blocked_count, :integer, min: 0
    field :readiness_level, :string
    field :readiness_review_required_count, :integer, min: 0
    field :ready_for_import_count, :integer, min: 0
    field :report_id, :stable_id
    field :schema_error_count, :integer, min: 0
    field :schema_validation_failed_report_count, :integer, min: 0
    field :schema_validation_report_count, :integer, min: 0
    field :schema_warning_count, :integer, min: 0
    field :source_readiness_report_id, :stable_id
    field :unknown_model_count, :integer, min: 0
    field :validated_contract, :string
    field :validation_mode, :string
  end

  def semantic_checks(report, path) do
    rows = report["evidence"] || []

    []
    |> equal(path, report, "evidence_count", length(rows))
    |> equal(path, report, "status", summary_status(rows))
    |> equal(
      path,
      report,
      "input_contracts",
      input_contracts(rows),
      "must match evidence schema contracts"
    )
    |> equal(
      path,
      report,
      "evidence_status_counts",
      status_counts(rows),
      "must match evidence row statuses"
    )
    |> equal(
      path,
      report,
      "evidence_refs_by_status",
      refs_by(rows, "status"),
      "must match evidence refs grouped by status"
    )
    |> equal(
      path,
      report,
      "evidence_refs_by_contract",
      refs_by(rows, "schema_contract"),
      "must match evidence refs grouped by contract"
    )
    |> equal(
      path,
      report,
      "blocked_evidence_count",
      Enum.count(rows, &(&1["status"] == "blocked"))
    )
    |> equal(
      path,
      report,
      "review_required_evidence_count",
      Enum.count(rows, &(&1["status"] == "review_required"))
    )
    |> equal(
      path,
      report,
      "accepted_evidence_count",
      Enum.count(rows, &(&1["status"] == "accepted_for_use"))
    )
    |> aggregate_counts(path, report, rows)
    |> evidence_checks(path <> ".evidence", rows)
  end

  defp aggregate_counts(issues, path, report, rows) do
    Enum.reduce(@count_fields, issues, fn field, acc ->
      equal(acc, path, report, field, sum(rows, field))
    end)
  end

  defp evidence_checks(issues, path, rows) do
    rows
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {row, index}, acc ->
      evidence_row_checks(acc, "#{path}[#{index}]", row)
    end)
  end

  defp evidence_row_checks(issues, path, row) do
    issues
    |> model_acceptance_counts(path, row)
    |> row_status(
      path,
      row,
      "operational_readiness_report.v1",
      readiness_status(row),
      "must match operational-readiness evidence counts"
    )
    |> row_status(
      path,
      row,
      "quality_gate_report.v1",
      quality_gate_status(row),
      "must match quality-gate evidence counts"
    )
    |> row_status(
      path,
      row,
      "schema_validation_report.v1",
      schema_validation_status(row),
      "must match schema-validation evidence counts"
    )
    |> row_status(
      path,
      row,
      "schema_validation_batch_report.v1",
      batch_status(row),
      "must match schema-validation batch evidence counts"
    )
    |> row_status(
      path,
      row,
      "validation_reference_fixture_report.v1",
      fixture_status(row),
      "must match validation-fixture evidence counts"
    )
  end

  defp row_status(
         issues,
         path,
         %{"schema_contract" => contract} = row,
         contract,
         expected,
         message
       ),
       do: expect_field_equals(issues, path, row, "status", expected, message)

  defp row_status(issues, _path, _row, _contract, _expected, _message), do: issues

  defp model_acceptance_counts(
         issues,
         path,
         %{"schema_contract" => "model_acceptance_report.v1"} = row
       ) do
    expected =
      [
        {"accepted", row["model_accepted_count"]},
        {"review_required", row["model_review_required_count"]},
        {"blocked", row["model_blocked_count"]}
      ]
      |> Enum.filter(fn {_status, count} -> is_integer(count) and count > 0 end)
      |> Map.new()

    issues
    |> expect_field_equals(
      path,
      row,
      "status_counts",
      expected,
      "must match model acceptance evidence counts"
    )
    |> model_ids_by_status(path, row, expected)
  end

  defp model_acceptance_counts(issues, _path, _row), do: issues

  defp model_ids_by_status(issues, path, %{"model_ids_by_status" => by_status}, expected_counts) do
    actual =
      for {status, ids} <- by_status, is_list(ids), into: %{}, do: {status, length(ids)}

    if actual == expected_counts,
      do: issues,
      else: [
        error("#{path}.model_ids_by_status", "must match model acceptance evidence status counts")
        | issues
      ]
  end

  defp model_ids_by_status(issues, _path, _row, _expected), do: issues

  defp readiness_status(row) do
    cond do
      positive?(row["readiness_blocked_count"]) -> "blocked"
      positive?(row["readiness_review_required_count"]) -> "review_required"
      true -> "accepted_for_use"
    end
  end

  defp quality_gate_status(row) do
    cond do
      positive?(row["quality_gate_blocked_count"]) -> "blocked"
      positive?(row["quality_gate_review_count"]) -> "review_required"
      true -> "accepted_for_use"
    end
  end

  defp schema_validation_status(row) do
    cond do
      positive?(row["schema_error_count"]) -> "blocked"
      positive?(row["schema_warning_count"]) -> "review_required"
      true -> "accepted_for_use"
    end
  end

  defp batch_status(row) do
    cond do
      positive?(row["schema_validation_failed_report_count"]) -> "blocked"
      positive?(row["schema_warning_count"]) -> "review_required"
      true -> "accepted_for_use"
    end
  end

  defp fixture_status(row),
    do: if(positive?(row["fixture_failed_count"]), do: "blocked", else: "accepted_for_use")

  defp positive?(count), do: is_integer(count) and count > 0

  defp summary_status([]), do: "missing_evidence"

  defp summary_status(rows) do
    statuses = Enum.map(rows, & &1["status"])

    cond do
      "blocked" in statuses -> "blocked"
      "review_required" in statuses -> "review_required"
      true -> "accepted_for_use"
    end
  end

  defp input_contracts([]), do: nil

  defp input_contracts(rows),
    do:
      rows
      |> Enum.map(& &1["schema_contract"])
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.sort()

  defp status_counts([]), do: nil

  defp status_counts(rows),
    do: rows |> Enum.map(& &1["status"]) |> Enum.reject(&is_nil/1) |> Enum.frequencies()

  defp refs_by([], _field), do: nil

  defp refs_by(rows, field) do
    rows
    |> Enum.group_by(&(&1[field] || "unknown"), & &1["evidence_ref"])
    |> Map.new(fn {value, refs} -> {to_string(value), Enum.reject(refs, &is_nil/1)} end)
  end

  defp sum(rows, field) do
    rows
    |> Enum.map(fn row ->
      case row[field] do
        value when is_integer(value) and value >= 0 -> value
        _other -> 0
      end
    end)
    |> Enum.sum()
  end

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
