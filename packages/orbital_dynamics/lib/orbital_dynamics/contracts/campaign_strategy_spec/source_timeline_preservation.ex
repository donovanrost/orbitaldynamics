defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelinePreservation do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_count, :integer, min: 0
  field :activity_id, :stable_id
  field :activity_type, :string
  field :approval_status, :string
  field :approved, :boolean
  field :assumptions, :map, schema: %{"additionalProperties" => true}
  field :executed, :boolean
  field :invalid_activity_input, :boolean
  field :invalid_activity_input_reason, :string
  field :locked, :boolean
  field :model, :string
  field :mutable_activity_count, :integer, min: 0
  field :mutable_activity_ids, list_of(:stable_id)
  field :preservation_sensitive_activity_count, :integer, min: 0
  field :preservation_sensitive_activity_ids, list_of(:stable_id)
  field :preservation_sensitive_timeline_ids, list_of(:stable_id)
  field :preserve_activity_count, :integer, min: 0
  field :preserve_activity_ids, list_of(:stable_id)
  field :preserve_timeline_ids, list_of(:stable_id)
  field :protection_category, :string
  field :protection_decision, :string
  field :protection_reason, :string
  field :reason, :string
  field :requires_operator_review, :boolean
  field :requires_preservation, :boolean
  field :review_change_activity_count, :integer, min: 0
  field :review_change_activity_ids, list_of(:stable_id)
  field :review_change_timeline_ids, list_of(:stable_id)
  field :schema_contract, :string
  field :source, :string
  field :status, :string
  field :timeline_id, :stable_id

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :timeline_preservation_status, enum(["clear", "preservation_required", "review_required"])
  field :validation_level, :string
end
