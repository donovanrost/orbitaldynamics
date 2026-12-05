defmodule OrbitalDynamics.Contracts.SchemaOperationsValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, require_fields: 4]

  alias Orbital.Artifact.Catalog

  # `schema_validation_report.v1` and `schema_validation_batch_report.v1` are spec-backed
  # (`OrbitalDynamics.Schema.Validation*ReportSpec`); embedded copies resolve through the catalogue.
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

  def validate(issues, path, artifact, contract_name) do
    issues
    |> require_fields(path, artifact, required_fields(contract_name))
    |> validate_artifact(path, artifact, contract_name)
  end

  defp validate_artifact(issues, path, artifact, "campaign_request_lint.v1"),
    do: OrbitalDynamics.Contracts.LintContracts.validate_campaign_request(issues, path, artifact)

  defp required_fields(contract_name) do
    OrbitalDynamics.Contracts.LintRegistryContracts.contracts()
    |> Orbital.Artifact.ContractRegistry.fetch!(contract_name)
    |> Map.fetch!("required_fields")
  end
end
