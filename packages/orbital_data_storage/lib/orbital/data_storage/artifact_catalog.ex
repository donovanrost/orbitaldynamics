defmodule Orbital.DataStorage.ArtifactCatalog do
  @moduledoc false
  @behaviour Orbital.Artifact.Catalog
  @impl true
  def contract_modules, do: [Orbital.DataStorage.Budget.Spec]
end
