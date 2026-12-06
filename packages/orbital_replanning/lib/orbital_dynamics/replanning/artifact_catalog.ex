defmodule OrbitalDynamics.Replanning.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_replanning: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.CampaignPlanner.BranchComparisonReportSpec,
      OrbitalDynamics.CampaignPlanner.CampaignRepairSpec,
      OrbitalDynamics.CampaignPlanner.CampaignStrategySpec,
      OrbitalDynamics.CampaignPlanner.PlanDeltaSpec,
      OrbitalDynamics.CampaignPlanner.StrategyBranchSpec,
      OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec,
      OrbitalDynamics.CandidateRefresh.InvalidatedCandidateSpec,
      OrbitalDynamics.HandoffManifest.ManifestSpec,
      OrbitalDynamics.OperatorReview.PackageSpec,
      OrbitalDynamics.TimelineFeedback.ReportSpec
    ]
  end

  @doc """
  Recognises repair and strategy artifacts by their planner generation. Anything else passes to
  the next catalogue.
  """
  @impl true
  def infer(%{"schema_version" => 3, "planner" => "campaign_planner.v2"} = artifact, opts) do
    if is_nil(Keyword.get(opts, :contract) || Keyword.get(opts, :schema_contract)),
      do: {:ok, "campaign_repair.v3", artifact},
      else: :pass
  end

  def infer(%{"schema_version" => 4, "planner" => "campaign_planner.v3"} = artifact, opts) do
    if is_nil(Keyword.get(opts, :contract) || Keyword.get(opts, :schema_contract)),
      do: {:ok, "campaign_strategy.v4", artifact},
      else: :pass
  end

  def infer(_artifact, _opts), do: :pass
end
