defmodule Orbital.EstimationStudy.ArtifactCatalog do
  @moduledoc false
  @behaviour Orbital.Artifact.Catalog
  @impl true
  def contract_modules, do: [Orbital.EstimationStudy.TrackingInputSpec]
end
