defmodule Orbital.Components.ArtifactCatalog do
  @moduledoc false
  @behaviour Orbital.Artifact.Catalog
  @impl true
  def contract_modules, do: [Orbital.Components.Record, Orbital.Components.Binding]
end
