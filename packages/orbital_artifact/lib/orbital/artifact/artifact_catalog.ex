defmodule Orbital.Artifact.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_artifact: the contracts that describe the registry itself
  (`capability_catalog.v1`). Registered under `:artifact_catalogs` in the package's `mix.exs`;
  see `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Artifact.CapabilityCatalogSpec
    ]
  end
end
