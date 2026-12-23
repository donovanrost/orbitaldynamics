defmodule Orbital.Conjunction.ArtifactCatalog do
  @moduledoc "Registered conjunction assessment contracts."
  @behaviour Orbital.Artifact.Catalog
  @impl true
  def contract_modules,
    do: [Orbital.Conjunction.Screening.ReportSpec, Orbital.Conjunction.Avoidance.ReportSpec]
end
