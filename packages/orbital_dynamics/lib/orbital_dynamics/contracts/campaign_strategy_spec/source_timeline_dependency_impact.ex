defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineDependencyImpact do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :scope, enum(["source", "replacement"]), required: true
  field :dependency_impact_status, enum(["review_required"]), required: true

  field :required_operator_action,
        enum([
          "monitor_activity",
          "none_locked_activity",
          "none_terminal_activity",
          "prepare_scheduler_handoff",
          "resolve_blocked_activity",
          "resolve_contact_conflict",
          "resolve_rejected_activity",
          "review_activity_approval",
          "review_command_contact",
          "review_duplicate_timeline_identity",
          "review_invalid_activity_input",
          "review_invalid_scheduler_handoff",
          "review_terminal_activity_exception",
          "review_timeline_integrity"
        ]),
        required: true

  field :operator_action_reason,
        enum([
          "dependency_changed_or_removed_source_activity",
          "exclusivity_changed_or_removed_source_activity",
          "dependency_and_exclusivity_changed_or_removed_source_activity"
        ]),
        required: true

  field :activity_id, :stable_id, required: true
  field :timeline_id, :stable_id, required: true
  field :activity_type, :string, required: true
  field :approval_status, :string
  field :dependency_activity_ids, list_of(:stable_id)
  field :dependency_timeline_ids, list_of(:stable_id)
  field :exclusive_with_activity_ids, list_of(:stable_id)
  field :exclusive_with_timeline_ids, list_of(:stable_id)
  field :impacted_dependency_activity_ids, list_of(:stable_id)
  field :impacted_dependency_timeline_ids, list_of(:stable_id)
  field :impacted_exclusive_with_activity_ids, list_of(:stable_id)
  field :impacted_exclusive_with_timeline_ids, list_of(:stable_id)
  field :status, :string
end
