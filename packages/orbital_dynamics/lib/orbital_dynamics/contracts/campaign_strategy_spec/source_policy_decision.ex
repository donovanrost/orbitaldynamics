defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourcePolicyDecision do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :assumptions, :map, schema: %{"additionalProperties" => true}

  field :classification,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])

  field :escalations, list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.Escalations))
  field :model_limits, list_of(:string)
  field :policy_bundle_id, :stable_id
  field :schema_contract, :string, const: "policy_decision.v1"
end
