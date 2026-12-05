defmodule OrbitalDynamics.Planning.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_planning: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `OrbitalDynamics.Artifact.Catalog`.
  """

  @behaviour OrbitalDynamics.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.ActivityTemplateCatalog.Contract,
      OrbitalDynamics.Communications.DownlinkLinkBudget.Contract,
      OrbitalDynamics.ResourceStateTrace.Contract
    ]
  end
end
