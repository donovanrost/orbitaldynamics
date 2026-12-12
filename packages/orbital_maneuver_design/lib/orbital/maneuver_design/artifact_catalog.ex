defmodule Orbital.ManeuverDesign.ArtifactCatalog do
  @moduledoc "Maneuver design artifact contracts."
  @behaviour Orbital.Artifact.Catalog
  @impl true
  def contract_modules,
    do: [
      Orbital.ManeuverDesign.PlanSpec,
      Orbital.ManeuverDesign.BudgetSpec,
      Orbital.ManeuverDesign.StationKeepingSpec
    ]
end
