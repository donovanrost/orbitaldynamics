defmodule OrbitalDynamics.Contracts.ActivityArtifactValidation do
  @moduledoc false

  alias OrbitalDynamics.Contracts.PlannedActivityContracts
  alias OrbitalDynamics.Contracts.PlannedActivityRegistryContracts
  alias Orbital.Artifact.ContractRegistry, as: Registry

  @planned_activity "planned_activity.v1"

  def validate_planned(issues, path, activity) do
    PlannedActivityContracts.validate(
      issues,
      path,
      activity,
      contract(PlannedActivityRegistryContracts, @planned_activity)
    )
  end

  defp contract(registry_module, contract_name) do
    registry_module.contracts()
    |> Registry.fetch!(contract_name)
  end
end
