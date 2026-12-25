defmodule Orbital.Evidence.ArtifactCatalog do
  @moduledoc "Contracts for independently generated comparison evidence."
  @behaviour Orbital.Artifact.Catalog
  @impl true
  def contract_modules,
    do: [
      Orbital.Evidence.EventComparison.Spec,
      Orbital.Evidence.TrajectoryComparison.Spec,
      Orbital.Evidence.TrajectoryComparison.SpecV2,
      Orbital.Evidence.ModelReport.Spec
    ]

  @impl true
  def infer(_, _), do: :pass
end
