defmodule Orbital.Studies.Manifest.LintReportSpec do
  @moduledoc """
  Contract of `study_manifest_lint.v1`, the report `mix orbital.study.lint` writes for a
  study manifest (`Orbital.Studies.Manifest.lint_report_base/0`).

  Shapes are derived; the semantic checks tie the status and counts to the diagnostics and
  keep issue codes and outputs inside the supported vocabularies.
  """

  use Orbital.Artifact.Spec,
    contract: "study_manifest_lint.v1",
    revision: 2,
    family: "study_manifest_lint",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  schema_contract_field()
  schema_version_field()
  field :schema_id, :string, required: true

  field :manifest_schema_contract, :string,
    required: true,
    schema: %{"enum" => ["study_manifest.v2", "study_manifest.v3"]}

  field :manifest_schema_id, :string, required: true
  field :validation_mode, :string, required: true, const: "study_manifest_lint"

  field :semantic_validator, :string,
    required: true,
    const: "study_manifest.from_map + study_runner.validate_run_inputs"

  field :lint_task, :string, required: true
  field :schema_export_command, :string, required: true

  field :supported, :object, required: true do
    field :lint_error_codes, list_of(:string), required: true
    field :outputs, list_of(:string), required: true
    field :propagators, list_of(:string), required: true
    field :search_objectives, list_of(:string)
  end

  field :manifest, :object, required: true do
    field :sha256, :string
  end

  field :status, enum(["pass", "fail"]), required: true
  field :error_count, :integer, required: true, min: 0
  field :warning_count, :integer, required: true, min: 0

  field :errors, list_of(:object), required: true do
    field :code, :string, required: true
    field :path, :string, required: true
    field :message, :string, required: true
    field :details, :map, required: true
  end

  field :warnings, list_of(:object), required: true do
    field :code, :string, required: true
    field :path, :string, required: true
    field :message, :string, required: true
    field :details, :map, required: true
  end

  field :study_id, :string, nullable: true
  field :scenario_count, :integer, min: 0, nullable: true
  field :outputs, list_of(:string)

  def semantic_checks(report, path) do
    errors = report["errors"]
    warnings = report["warnings"]
    supported = report["supported"]
    codes = supported["lint_error_codes"]
    outputs = report["outputs"] || []

    []
    |> code_checks(path <> ".errors", errors, codes)
    |> code_checks(path <> ".warnings", warnings, codes)
    |> output_checks(path <> ".outputs", outputs, supported["outputs"])
    |> equal(path, report, "status", if(errors == [], do: "pass", else: "fail"))
    |> equal(path, report, "error_count", length(errors))
    |> equal(path, report, "warning_count", length(warnings))
  end

  defp code_checks(issues, path, rows, supported_codes) do
    rows
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {row, index}, acc ->
      if row["code"] in supported_codes,
        do: acc,
        else: [
          error("#{path}[#{index}].code", "must be one of #{inspect(supported_codes)}") | acc
        ]
    end)
  end

  defp output_checks(issues, path, outputs, supported_outputs) do
    issues =
      if Enum.uniq(outputs) == outputs,
        do: issues,
        else: [error(path, "must not contain duplicate outputs") | issues]

    if Enum.all?(outputs, &(&1 in supported_outputs)),
      do: issues,
      else: [error(path, "must be included in supported.outputs") | issues]
  end

  defp equal(issues, path, report, field, expected),
    do: expect_field_equals(issues, path, report, field, expected, "must equal #{expected}")
end
