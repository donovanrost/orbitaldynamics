defmodule OrbitalDynamics.Contracts.StrategyManeuverRegistryContracts do
  @moduledoc false

  @behaviour Orbital.Artifact.Contract

  alias OrbitalDynamics.Contracts.CampaignArtifactValidation

  @impl true
  def contracts do
    %{
      "strategy_recommendation.v1" => %{
        "schema_contract" => "strategy_recommendation.v1",
        "artifact_family" => "strategy_recommendation",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "recommended_branch_id",
          "approval_status",
          "reason",
          "ranked_branch_ids",
          "tradeoffs",
          "explanation",
          "risks_remaining",
          "requires_approval"
        ],
        "optional_fields" => [
          "status",
          "eligibility_status",
          "authority_context",
          "authority_context_evaluation",
          "counterfactual"
        ],
        "nested_contracts" => ["approval_requirement.v1", "authority_context.v1"]
      }
    }
  end

  @impl true
  def validate_contract("strategy_recommendation.v1", _contract, artifact) do
    CampaignArtifactValidation.validate_recommendation_artifact([], "$", artifact)
  end
end
