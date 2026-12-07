defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` over the produced surfaces of a strategy artifact:
  branch comparison evidence, ranking and Pareto evidence, embedded report surfaces and
  operational feedback provenance. Each section lives in its own module under this namespace;
  this entry runs them in a fixed order.
  """

  alias Orbital.Artifact.StableIdValidation

  alias Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.{
    BranchEvidence,
    EventSummary,
    FeedbackEvidence,
    RecommendationEvidence,
    RepairEvidence,
    ReportSurfaces,
    ResourceProjection
  }

  def validate(issues, artifact) do
    issues
    |> StableIdValidation.validate_optional_stable_ids("$", artifact, ["source_repair_id"])
    |> RecommendationEvidence.validate(artifact)
    |> EventSummary.validate(artifact)
    |> BranchEvidence.validate(artifact)
    |> ResourceProjection.validate(artifact)
    |> FeedbackEvidence.validate(artifact)
    |> RepairEvidence.validate(artifact)
    |> ReportSurfaces.validate(artifact)
  end
end
