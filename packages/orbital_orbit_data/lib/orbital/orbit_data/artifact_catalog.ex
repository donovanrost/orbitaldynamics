defmodule Orbital.OrbitData.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_orbit_data: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.OrbitData.AcceptedStateContract
    ]
  end
end
