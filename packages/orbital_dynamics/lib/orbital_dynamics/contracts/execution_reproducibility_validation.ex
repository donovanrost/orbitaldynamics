defmodule OrbitalDynamics.Contracts.ExecutionReproducibilityValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [require_fields: 4]

  def validate(issues, path, artifact, contract_name) do
    issues
    |> require_fields(path, artifact, required_fields(contract_name))
    |> validate_artifact(path, artifact, contract_name)
  end

  defp validate_artifact(issues, path, artifact, "execution_report.v1"),
    do: OrbitalDynamics.Contracts.ExecutionReportContracts.validate(issues, path, artifact)

  defp validate_artifact(issues, path, artifact, "monte_carlo_reproducibility_report.v1"),
    do:
      OrbitalDynamics.Contracts.MonteCarloReproducibilityContracts.validate(
        issues,
        path,
        artifact
      )

  defp required_fields(contract_name) do
    OrbitalDynamics.Contracts.ExecutionReproducibilityRegistryContracts.contracts()
    |> Orbital.Artifact.ContractRegistry.fetch!(contract_name)
    |> Map.fetch!("required_fields")
  end
end
