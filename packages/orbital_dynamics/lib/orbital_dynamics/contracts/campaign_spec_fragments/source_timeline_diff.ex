defmodule OrbitalDynamics.CampaignPlanner.SpecFragments.SourceTimelineDiff do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :rank, :integer, required: true
  field :timeline_id, :stable_id, required: true
  field :diff_status, enum(["added", "removed", "changed", "unchanged"]), required: true
  field :changed_fields, list_of(:string), required: true
  field :requires_operator_review, :boolean, required: true

  field :required_operator_action,
        enum([
          "none",
          "record_timeline_change",
          "review_added_activity",
          "review_changed_executed_activity",
          "review_changed_protected_activity",
          "review_duplicate_timeline_identity",
          "review_invalid_activity_input",
          "review_removed_activity",
          "review_removed_executed_activity",
          "review_removed_protected_activity",
          "review_timeline_change",
          "review_timeline_integrity"
        ]),
        required: true

  field :reason, :string, required: true

  field :approval_transition,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalTransition)

  field :duplicate_timeline_identity_scope, :string
  field :end_delta_s, :number
  field :operator_action_reason, :string

  field :replacement_activity_context,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)

  field :replacement_activity_id, :stable_id
  field :replacement_activity_type, :string
  field :replacement_allow_overlap, :boolean
  field :replacement_approval_status, :string
  field :replacement_duplicate_activities, list_of(:map)
  field :replacement_duplicate_activity_count, :integer, min: 0
  field :replacement_duplicate_activity_ids, list_of(:stable_id)
  field :replacement_ends_at_s, :number
  field :replacement_ground_station_id, :stable_id
  field :replacement_locked, :boolean
  field :replacement_protection_category, :string

  field :replacement_protection_decision,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ReplacementProtectionDecision)

  field :replacement_protection_reason, :string
  field :replacement_source_window_id, :stable_id
  field :replacement_spacecraft_id, :stable_id
  field :replacement_starts_at_s, :number
  field :replacement_status, :string
  field :replacement_target_id, :stable_id

  field :replacement_timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :scenario_id, :stable_id

  field :source_activity_context,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)

  field :source_activity_id, :stable_id
  field :source_activity_type, :string
  field :source_allow_overlap, :boolean
  field :source_approval_status, :string
  field :source_duplicate_activities, list_of(:map)
  field :source_duplicate_activity_count, :integer, min: 0
  field :source_duplicate_activity_ids, list_of(:stable_id)
  field :source_ends_at_s, :number
  field :source_ground_station_id, :stable_id
  field :source_locked, :boolean
  field :source_protection_category, :string

  field :source_protection_decision,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ReplacementProtectionDecision)

  field :source_protection_reason, :string
  field :source_source_window_id, :stable_id
  field :source_spacecraft_id, :stable_id
  field :source_starts_at_s, :number
  field :source_status, :string
  field :source_target_id, :stable_id

  field :source_timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :start_delta_s, :number

  field :status_transition,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalTransition)

  field :timeline_identity_collision, :boolean
  field :transition_decision, enum(["none", "preserve_source", "record", "review"])
  field :transition_decision_reason, :string
end
