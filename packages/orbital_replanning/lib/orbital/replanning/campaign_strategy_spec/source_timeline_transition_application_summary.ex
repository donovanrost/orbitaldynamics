defmodule Orbital.Replanning.CampaignStrategySpec.SourceTimelineTransitionApplicationSummary do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    const: "timeline_transition_application_summary.v2"

  field :model, :string,
    required: true,
    const: "artifact_only_timeline_transition_application_summary"

  field :validation_level, :string, required: true, const: "artifact_contract"

  field :source_artifact_type, :string,
    required: true,
    const: "timeline_transition_application_report.v2"

  field :source, :string, required: true
  field :source_activity_count, :integer, required: true, min: 0
  field :replacement_activity_count, :integer, required: true, min: 0
  field :application_count, :integer, required: true, min: 0
  field :selected_activity_count, :integer, required: true, min: 0
  field :review_required_count, :integer, required: true, min: 0
  field :preserved_source_count, :integer, required: true, min: 0
  field :recorded_replacement_count, :integer, required: true, min: 0
  field :withheld_review_count, :integer, required: true, min: 0
  field :selected_timeline_integrity_review_count, :integer, required: true, min: 0
  field :selected_timeline_integrity_issue_count, :integer, required: true, min: 0

  field :selected_timeline_integrity_issue_types,
        list_of(
          enum([
            "dependency_cycle",
            "dependency_order_violation",
            "duplicate_dependency_activity",
            "duplicate_dependency_timeline",
            "duplicate_exclusivity_activity",
            "duplicate_exclusivity_timeline",
            "exclusivity_group_overlap",
            "exclusivity_overlap",
            "invalid_activity_input",
            "missing_dependency_activity",
            "missing_dependency_timeline",
            "self_dependency_activity",
            "self_dependency_timeline"
          ])
        ),
        required: true

  field :application_status_counts, map_of(integer(min: 0)),
    required: true,
    keys: [
      "no_activity",
      "operator_review_required",
      "replacement_recorded",
      "replacement_unchanged",
      "selected_timeline_integrity_review_required",
      "source_preserved_pending_review",
      "source_unchanged"
    ]

  field :transition_decision_counts, map_of(integer(min: 0)),
    required: true,
    keys: ["none", "preserve_source", "record", "review"]

  field :required_operator_action_counts, map_of(integer(min: 0)),
    required: true,
    keys: [
      "none",
      "record_timeline_change",
      "review_activity_transition",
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

  field :selected_activity_ids, list_of(:stable_id), required: true
  field :selected_timeline_ids, list_of(:stable_id), required: true
  field :review_timeline_ids, list_of(:stable_id), required: true
  field :review_activity_ids, list_of(:stable_id), required: true

  field :review_timeline_ids_by_required_operator_action, map_of(list_of(:stable_id)),
    required: true

  field :review_timeline_ids_by_status_transition_category, map_of(list_of(:stable_id)),
    required: true

  field :review_timeline_ids_by_approval_transition_category, map_of(list_of(:stable_id)),
    required: true

  field :preserved_source_timeline_ids, list_of(:stable_id), required: true
  field :recorded_replacement_timeline_ids, list_of(:stable_id), required: true
  field :withheld_review_timeline_ids, list_of(:stable_id), required: true

  field :review_applications,
        list_of(nested(Orbital.Campaign.Planner.SpecFragments.Applications)),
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

  field :timeline_revision, :object do
    field :schema_contract, :string, required: true, const: "timeline_revision.v1"
    field :identity_scheme, :string, required: true, const: "sha256_canonical_json"
    field :canonicalization, :string, required: true, const: "timeline_revision_content.v1"

    field :prior_revision_id, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256("timeline_revision.sha256:"),
      schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}

    field :transition_batch_id, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256("timeline_transition_batch.sha256:"),
      schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}

    field :replacement_revision_id, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256("timeline_revision.sha256:"),
      schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}
  end
end
