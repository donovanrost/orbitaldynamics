defmodule OrbitalDynamics.Contracts.ActivityArtifactValidation do
  @moduledoc false

  alias OrbitalDynamics.Contracts.PlannedActivityContracts

  @planned_activity "planned_activity.v1"

  def validate_planned(issues, path, activity) do
    PlannedActivityContracts.validate(
      issues,
      path,
      activity,
      contract(@planned_activity)
    )
  end

  defp contract(contract_name) do
    {:ok, _module, contract} = Orbital.Artifact.Catalog.fetch(contract_name)
    contract
  end
end
