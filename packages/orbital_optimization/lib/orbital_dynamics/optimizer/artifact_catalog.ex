defmodule OrbitalDynamics.Optimizer.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_optimization: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `OrbitalDynamics.Artifact.Catalog`.
  """

  @behaviour OrbitalDynamics.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.Optimizer.LocalSearchCertificate.Contract
    ]
  end
end
