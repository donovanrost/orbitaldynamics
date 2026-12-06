defmodule Orbital.Replanning.CampaignStrategySpec.Assumptions do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :branch_id, :stable_id

  field :candidate_source,
        nested(Orbital.Replanning.CampaignStrategySpec.CandidateSource)

  field :model_limits, list_of(:string)
  field :repair_policy, :map, schema: %{"additionalProperties" => true}
  field :repair_scoring_policy, :map, schema: %{"additionalProperties" => true}
  field :strategy_policy, :map, schema: %{"additionalProperties" => true}
  field :what_if_events, list_of(nested(Orbital.Campaign.Planner.SpecFragments.Events))
end
