defmodule Orbital.Components.ArtifactCatalog do
  @moduledoc false
  @behaviour Orbital.Artifact.Catalog
  @impl true
  def contract_modules,
    do: [
      Orbital.Components.Record,
      Orbital.Components.Binding,
      Orbital.Components.Design,
      Orbital.Components.Mass,
      Orbital.Components.OperatingConditions,
      Orbital.Components.Compilation,
      Orbital.Components.FidelityDeclaration,
      Orbital.Components.FidelityReport
    ]
end
