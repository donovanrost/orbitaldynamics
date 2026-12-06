defmodule OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.BaseScoringPolicy do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_count_penalty, :number
  field :contact_value_weight, :number
  field :downlink_completion_weight, :number
  field :downlink_rate_mb_s, :number
  field :eclipse_penalty_weight, :number
  field :required_downlink_mb, :number
  field :resource_projection_weight, :number
  field :target_value_weight, :number
  field :timeline_precondition_weight, :number
end
