defmodule Orbital.Assurance.Validation.SchemaValidationBatchReportSpec do
  @moduledoc """
  Contract of `schema_validation_batch_report.v1`: the outcome of validating every artifact
  of a directory (`mix orbital_dynamics.schema.lint`).

  The nested reports are `schema_validation_report.v1` documents; the semantic checks roll
  their counts and statuses up.
  """

  use Orbital.Artifact.Spec,
    contract: "schema_validation_batch_report.v1",
    family: "schema_validation_batch_report",
    version: 1,
    nested_contracts: ["schema_validation_report.v1"]

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  alias Orbital.Assurance.Validation.SchemaValidationReportSpec

  @model_limits {Orbital.Artifact.ContractRegistryCapability, :model_limits, []}

  schema_contract_field()
  field :validation_mode, enum(["artifact_directory"]), required: true
  field :input_dir, :string, required: true
  field :file_count, :integer, required: true, min: 0
  field :artifact_count, :integer, required: true, min: 0
  field :skipped_count, :integer, required: true, min: 0

  field :skipped_artifacts, list_of(:object), required: true do
    field :path, :string, required: true
    field :reason, :string, required: true
  end

  field :status, enum(["pass", "fail"]), required: true
  field :error_count, :integer, required: true, min: 0
  field :warning_count, :integer, required: true, min: 0

  field :reports, list_of(:object), required: true do
    field :path, :string, required: true
    field :report, nested(SchemaValidationReportSpec), required: true
  end

  field :model, :string, const: "executable_artifact_contract_batch_validation"

  field :model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match schema validation model limits"

  field :status_counts, map_of(integer(min: 0)), keys: ["pass", "fail"]
  field :remediation_count, :integer, min: 0

  def semantic_checks(report, path) do
    reports = report["reports"]
    skipped = report["skipped_artifacts"]
    nested = Enum.map(reports, & &1["report"])

    totals =
      Enum.reduce(nested, {0, 0, 0}, fn nested_report, {errors, warnings, remediation} ->
        {
          errors + integer_or_zero(nested_report["error_count"]),
          warnings + integer_or_zero(nested_report["warning_count"]),
          remediation + integer_or_zero(nested_report["remediation_count"])
        }
      end)

    {error_count, warning_count, remediation_count} = totals

    []
    |> equal(path, report, "file_count", length(reports) + length(skipped))
    |> equal(path, report, "artifact_count", length(reports))
    |> equal(path, report, "skipped_count", length(skipped))
    |> equal(path, report, "status", if(error_count == 0, do: "pass", else: "fail"))
    |> expect_field_equals(
      path,
      report,
      "status_counts",
      nested |> Enum.map(& &1["status"]) |> Enum.reject(&is_nil/1) |> Enum.frequencies(),
      "must equal nested schema-validation report status counts"
    )
    |> equal(path, report, "error_count", error_count)
    |> equal(path, report, "warning_count", warning_count)
    |> equal(path, report, "remediation_count", remediation_count)
  end

  defp integer_or_zero(value) when is_integer(value), do: value
  defp integer_or_zero(_value), do: 0

  defp equal(issues, path, report, field, expected),
    do: expect_field_equals(issues, path, report, field, expected, "must equal #{expected}")
end
