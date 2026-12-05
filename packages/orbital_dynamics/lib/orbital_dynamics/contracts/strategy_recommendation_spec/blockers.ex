defmodule OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.Blockers do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :reason, :string, required: true
  field :actual, :number
  field :metric, :string
  field :operator, :string
  field :threshold, :number
end
