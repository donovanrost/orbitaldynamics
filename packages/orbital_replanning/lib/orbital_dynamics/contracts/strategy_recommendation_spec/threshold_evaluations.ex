defmodule OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.ThresholdEvaluations do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :type, :string, required: true
  field :source_contract, :string, required: true
  field :metric, :string, required: true
  field :operator, :string, required: true
  field :actual, :number, required: true
  field :threshold, :number, required: true
  field :status, enum(["pass", "fail"]), required: true
  field :required_volume_mb, :number
  field :supported_volume_mb, :number
end
