defmodule Orbital.Review.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_review: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Review.HandoffManifest.ManifestSpec
    ]
  end
end
