defmodule OrbitalDynamics.Communications.DownlinkLinkBudget.ContractChecks do
  @moduledoc """
  Validates an embedded `downlink_link_budget.v1` through the artifact catalogue.

  The contract is the spec `OrbitalDynamics.Communications.DownlinkLinkBudget.Spec`; this
  helper lets other artifacts' hand validators check a budget they embed
  (`link_capacity_report`, `contact_allocation_report`, `resource_state_trace`, ...).
  """

  def validate(issues, path, artifact),
    do:
      Orbital.Artifact.Catalog.validate_embedded(
        issues,
        path,
        "downlink_link_budget.v1",
        artifact
      )
end
