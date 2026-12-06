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
end
