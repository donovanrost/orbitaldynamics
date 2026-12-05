defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineActivityState do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id
  field :activity_ids, list_of(:stable_id)

  field :approval_transition,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalTransition)

  field :model, :string, const: "artifact_only_timeline_activity_state"
  field :planned_approval_category, :string
  field :planned_approval_status, :string
  field :planned_executed, :boolean
  field :planned_locked, :boolean
  field :planned_status, :string
  field :planned_status_category, :string
  field :realized_approval_category, :string
  field :realized_approval_status, :string
  field :realized_executed, :boolean
  field :realized_locked, :boolean

  field :realized_protection_decision,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ReplacementProtectionDecision)

  field :realized_provider_counts, map_of(integer(min: 0))
  field :realized_source_quality_counts, map_of(integer(min: 0))
  field :realized_status, :string
  field :realized_status_category, :string
  field :realized_trust_boundaries, list_of(:string)
  field :realized_trust_boundary_status, :string
  field :review_activity_ids, list_of(:stable_id)
  field :review_required, :boolean
  field :row_count, :integer, min: 0
  field :schema_contract, :string, const: "timeline_activity_state.v1"

  field :source_protection_decision,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ReplacementProtectionDecision)

  field :state_status, :string

  field :status_transition,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalTransition)

  field :timeline_id, :stable_id
  field :validation_level, :string, const: "artifact_contract"
end
