defmodule Orbital.Replanning.Contracts.SchemaOperationsValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  alias Orbital.Artifact.Catalog

  # `schema_validation_report.v1` and `schema_validation_batch_report.v1` are spec-backed
  # (the schema validation report specs of the top package); embedded copies resolve through the catalogue.
  def validate_optional_schema_validation_report(issues, _path, nil), do: issues

  def validate_optional_schema_validation_report(issues, path, %{} = report),
    do: Catalog.validate_embedded(issues, path, "schema_validation_report.v1", report)

  def validate_optional_schema_validation_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_optional_schema_validation_batch_report(issues, _path, nil), do: issues

  def validate_optional_schema_validation_batch_report(issues, path, %{} = report),
    do: Catalog.validate_embedded(issues, path, "schema_validation_batch_report.v1", report)

  def validate_optional_schema_validation_batch_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]
end
