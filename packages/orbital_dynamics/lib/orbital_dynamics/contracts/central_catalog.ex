defmodule OrbitalDynamics.Contracts.CentralCatalog do
  @moduledoc """
  The orbital_dynamics catalogue: contract modules that have not yet moved to
  the package that produces them.

  This list shrinks during C5 as artifacts are converted to specs beside their
  producers. Registered under `:artifact_catalogs` in `mix.exs`; the full
  aggregate over every package is `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @modules [
    OrbitalDynamics.Contracts.CampaignPlanSpec,
    OrbitalDynamics.CampaignPlanner.CampaignRepairSpec,
    OrbitalDynamics.CampaignPlanner.CampaignStrategySpec,
    OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec
  ]

  @impl true
  def contract_modules, do: @modules

  @impl true
  def infer(artifact, opts) when is_map(artifact),
    do:
      OrbitalDynamics.Contracts.Inference.resolve(
        artifact,
        opts,
        Orbital.Artifact.Catalog.contracts()
      )

  def infer(_artifact, _opts), do: :pass
end
