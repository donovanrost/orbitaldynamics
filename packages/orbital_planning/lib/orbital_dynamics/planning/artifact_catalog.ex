defmodule OrbitalDynamics.Planning.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_planning: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.ActivityTemplateCatalog.Contract,
      OrbitalDynamics.Communications.CommandWindow.ReportSpec,
      OrbitalDynamics.Communications.ContactFilter.ReportSpec,
      OrbitalDynamics.Communications.DownlinkLinkBudget.Contract,
      OrbitalDynamics.Communications.LinkCapacity.RelayDataPathSummarySpec,
      OrbitalDynamics.ResourceStateTrace.Contract
    ]
  end
end
