defmodule Orbital.Replanning.CampaignRepairSpec.Deltas do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id, required: true
  field :activity_type, :string, required: true
  field :status, :string, required: true
  field :repair_action, :string, required: true
  field :planned, nested(Orbital.Replanning.CampaignRepairSpec.Planned)

  field :realized, :map,
    schema: %{"description" => "Original feedback evidence, including rejected input."}

  field :reason, :string

  field :replacement_activity_context,
        nested(Orbital.Campaign.Planner.SpecFragments.ActivityContext)

  field :replacement_activity_id, :stable_id
  field :replacement_timeline_id, :stable_id
  field :requires_approval, :boolean
  field :schema_contract, :string, const: "plan_delta.v2"

  field :source_activity_context,
        nested(Orbital.Campaign.Planner.SpecFragments.ActivityContext)

  field :source_timeline_id, :stable_id

  field :timeline_link, :object do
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
end
