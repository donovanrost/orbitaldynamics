defmodule Orbital.Activity.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_activity: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Activity.PlannedActivitySpec,
      Orbital.Activity.RealizedActivitySpec,
      Orbital.Activity.TemplateCatalog.TemplateSpec
    ]
  end
end
