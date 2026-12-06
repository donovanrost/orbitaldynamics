defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.TimelineLink do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :replacement_activity, :map, schema: %{"additionalProperties" => true}
  field :replacement_activity_id, :stable_id
  field :replacement_invalid_activity_input, :boolean
  field :replacement_invalid_activity_input_reason, :string
  field :replacement_timeline_id, :stable_id

  field :replacement_timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :source_activity, :map, schema: %{"additionalProperties" => true}
  field :source_activity_id, :stable_id
  field :source_invalid_activity_input, :boolean
  field :source_invalid_activity_input_reason, :string
  field :source_timeline_id, :stable_id

  field :source_timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end
end
