defmodule Orbital.Campaign.Planner.SpecFragments.Applications do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :rank, :integer, required: true
  field :timeline_id, :stable_id, required: true
  field :diff_status, enum(["added", "removed", "changed", "unchanged"]), required: true

  field :transition_decision, enum(["none", "preserve_source", "record", "review"]),
    required: true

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
  field :changed_fields, list_of(:string), required: true
  field :application_status, :string, required: true

  field :source_timeline_diff,
        nested(Orbital.Campaign.Planner.SpecFragments.SourceTimelineDiff), required: true

  field :approval_transition,
        nested(Orbital.Campaign.Planner.SpecFragments.ApprovalTransition)

  field :duplicate_timeline_identity_scope, :string
  field :operator_action_reason, :string
  field :replacement_activity_id, :stable_id
  field :replacement_activity_type, :string
  field :replacement_duplicate_activities, list_of(:map)
  field :replacement_duplicate_activity_count, :integer, min: 0
  field :replacement_duplicate_activity_ids, list_of(:stable_id)

  field :replacement_protection_decision,
        nested(Orbital.Campaign.Planner.SpecFragments.ReplacementProtectionDecision)

  field :selected_activity, :map, schema: %{"additionalProperties" => true}
  field :selected_activity_source, :string
  field :selected_dependency_cycle_activity_ids, list_of(:stable_id)
  field :selected_dependency_cycle_timeline_ids, list_of(:stable_id)
  field :selected_dependency_order_violation_activity_ids, list_of(:stable_id)
  field :selected_dependency_order_violation_timeline_ids, list_of(:stable_id)
  field :selected_duplicate_dependency_activity_ids, list_of(:stable_id)
  field :selected_duplicate_dependency_timeline_ids, list_of(:stable_id)
  field :selected_duplicate_exclusivity_activity_ids, list_of(:stable_id)
  field :selected_duplicate_exclusivity_timeline_ids, list_of(:stable_id)
  field :selected_exclusivity_violation_activity_ids, list_of(:stable_id)
  field :selected_exclusivity_violation_group, :string
  field :selected_exclusivity_violation_timeline_ids, list_of(:stable_id)
  field :selected_missing_dependency_activity_ids, list_of(:stable_id)
  field :selected_missing_dependency_timeline_ids, list_of(:stable_id)
  field :selected_self_dependency_activity_ids, list_of(:stable_id)
  field :selected_self_dependency_timeline_ids, list_of(:stable_id)
  field :selected_timeline_integrity_issue_count, :integer, min: 0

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
        )

  field :selected_timeline_integrity_issues, list_of(:map)
  field :selected_timeline_integrity_status, :string
  field :source_activity_id, :stable_id
  field :source_activity_type, :string
  field :source_duplicate_activities, list_of(:map)
  field :source_duplicate_activity_count, :integer, min: 0
  field :source_duplicate_activity_ids, list_of(:stable_id)

  field :source_protection_decision,
        nested(Orbital.Campaign.Planner.SpecFragments.ReplacementProtectionDecision)

  field :status_transition,
        nested(Orbital.Campaign.Planner.SpecFragments.ApprovalTransition)

  field :timeline_identity_collision, :boolean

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

  field :transition_decision_reason, :string
end
