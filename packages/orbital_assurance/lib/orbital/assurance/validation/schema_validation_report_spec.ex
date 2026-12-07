defmodule Orbital.Assurance.Validation.SchemaValidationReportSpec do
  @moduledoc """
  Contract of `schema_validation_report.v1`: the outcome of validating one artifact
  against its executable contract (`Orbital.Artifact.Catalog.validate/2`).

  Shapes and vocabularies are derived; the semantic checks replay the status and counts from
  the diagnostic lists.
  """

  use Orbital.Artifact.Spec,
    contract: "schema_validation_report.v1",
    family: "schema_validation_report",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  @model_limits {Orbital.Artifact.ContractRegistryCapability, :model_limits, []}

  schema_contract_field()
  field :model, :string, required: true, const: "executable_artifact_contract_validation"
  field :validation_mode, enum(["artifact_map", "artifact_file"]), required: true
  field :validated_contract, :string, required: true
  field :status, enum(["pass", "fail"]), required: true
  field :error_count, :integer, required: true, min: 0
  field :warning_count, :integer, required: true, min: 0

  field :errors, list_of(:object), required: true do
    field :severity, enum(["error", "warning"]), required: true
    field :path, :string, required: true
    field :message, :string, required: true
    field :remediation, :string
    field :schema_contract, :string
    field :artifact_path, :string
  end

  field :warnings, list_of(:object), required: true do
    field :severity, enum(["error", "warning"]), required: true
    field :path, :string, required: true
    field :message, :string, required: true
    field :remediation, :string
    field :schema_contract, :string
    field :artifact_path, :string
  end

  field :assumptions, :map, required: true
  field :artifact_path, :string
  field :validated_artifact_family, :string
  field :validated_schema_version, :integer

  field :model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match schema validation model limits"

  field :remediation_count, :integer, min: 0

  field :remediation, list_of(:object) do
    field :path, :string, required: true
    field :category, :string, required: true
    field :action, :string, required: true
    field :source_message, :string, required: true
  end

  def semantic_checks(report, path) do
    error_count = length(report["errors"])

    []
    |> equal(path, report, "status", if(error_count == 0, do: "pass", else: "fail"))
    |> equal(path, report, "error_count", error_count)
    |> equal(path, report, "warning_count", length(report["warnings"]))
    |> equal(path, report, "remediation_count", length(report["remediation"] || []))
  end

  defp equal(issues, path, report, field, expected),
    do: expect_field_equals(issues, path, report, field, expected, "must equal #{expected}")
end
