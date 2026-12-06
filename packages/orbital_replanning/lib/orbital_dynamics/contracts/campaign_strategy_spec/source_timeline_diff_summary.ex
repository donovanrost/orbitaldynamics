defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineDiffSummary do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string, required: true, const: "timeline_diff_summary.v1"
  field :model, :string, required: true, const: "artifact_only_timeline_diff_summary"
  field :validation_level, :string, required: true, const: "artifact_contract"
  field :source_artifact_type, :string, required: true, const: "timeline_diff_report.v2"
  field :source, :string, required: true
  field :source_activity_count, :integer, required: true, min: 0
  field :replacement_activity_count, :integer, required: true, min: 0
  field :row_count, :integer, required: true, min: 0
  field :added_count, :integer, required: true, min: 0
  field :removed_count, :integer, required: true, min: 0
  field :changed_count, :integer, required: true, min: 0
  field :unchanged_count, :integer, required: true, min: 0
  field :review_required_count, :integer, required: true, min: 0

  field :diff_status_counts, map_of(integer(min: 0)),
    required: true,
    keys: ["added", "removed", "changed", "unchanged"]

  field :transition_decision_counts, map_of(integer(min: 0)),
    required: true,
    keys: ["none", "preserve_source", "record", "review"]

  field :required_operator_action_counts, map_of(integer(min: 0)),
    required: true,
    keys: [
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
    ]

  field :changed_field_counts, map_of(integer(min: 0)), required: true

  field :status_transition_category_counts, map_of(integer(min: 0)),
    required: true,
    keys: [
      "executed_activity_changed",
      "executed_activity_removed",
      "execution_recorded",
      "repair_status_recorded",
      "status_added",
      "status_block_cleared",
      "status_blocked",
      "status_changed",
      "status_removed",
      "terminal_exception_recorded",
      "terminal_exception_reopened",
      "unsupported_status"
    ]

  field :approval_transition_category_counts, map_of(integer(min: 0)),
    required: true,
    keys: [
      "approval_added",
      "approval_blocked",
      "approval_changed",
      "approval_granted",
      "approval_regressed",
      "approval_rejected",
      "approval_removed",
      "approval_review_required",
      "protected_approval_removed",
      "unsupported_approval_status"
    ]

  field :added_timeline_ids, list_of(:stable_id), required: true
  field :removed_timeline_ids, list_of(:stable_id), required: true
  field :changed_timeline_ids, list_of(:stable_id), required: true
  field :unchanged_timeline_ids, list_of(:stable_id), required: true
  field :duplicate_timeline_identity_ids, list_of(:stable_id), required: true
  field :invalid_source_activity_input_ids, list_of(:stable_id), required: true
  field :invalid_replacement_activity_input_ids, list_of(:stable_id), required: true
  field :review_timeline_ids, list_of(:stable_id), required: true

  field :review_timeline_ids_by_required_operator_action, map_of(list_of(:stable_id)),
    required: true

  field :review_timeline_ids_by_status_transition_category, map_of(list_of(:stable_id)),
    required: true

  field :review_timeline_ids_by_approval_transition_category, map_of(list_of(:stable_id)),
    required: true

  field :timeline_ids_by_changed_field, map_of(list_of(:stable_id)), required: true

  field :review_rows,
        list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.SourceTimelineDiff)),
        required: true

  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :model_limits,
        list_of(
          enum([
            "artifact_level_only",
            "no_schedule_mutation",
            "no_command_execution",
            "derived_identity_when_no_persistent_timeline_id"
          ])
        ),
        required: true,
        const: [
          "artifact_level_only",
          "no_schedule_mutation",
          "no_command_execution",
          "derived_identity_when_no_persistent_timeline_id"
        ]

  field :duplicate_timeline_identity_count, :integer, min: 0
  field :invalid_replacement_activity_input_count, :integer, min: 0
  field :invalid_source_activity_input_count, :integer, min: 0
end
