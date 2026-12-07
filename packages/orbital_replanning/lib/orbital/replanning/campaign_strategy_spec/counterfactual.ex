defmodule Orbital.Replanning.CampaignStrategySpec.Counterfactual do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :branch_id, :stable_id, required: true
  field :score, :number, required: true

  field :branch_score_term_identity,
        nested(Orbital.Replanning.CampaignStrategySpec.ContentIdentity),
        required: true

  field :status,
        enum(["eligible", "infeasible", "policy_blocked", "infeasible_and_policy_blocked"]),
        required: true

  field :eligible, :boolean, required: true

  field :hard_feasibility,
        nested(Orbital.Replanning.CampaignStrategySpec.HardFeasibility),
        required: true

  field :policy_blocker, :map, required: true, nullable: true
  field :blocker_reasons, list_of(:string), required: true
  field :review_only, :boolean, required: true, const: true
  field :importable, :boolean, required: true, const: false
end
