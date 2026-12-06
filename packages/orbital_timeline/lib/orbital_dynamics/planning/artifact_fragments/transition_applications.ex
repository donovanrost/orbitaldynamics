defmodule OrbitalDynamics.Planning.ArtifactFragments.TransitionApplications do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:id, :stable_id, required: true)
  field(:rank, :integer, required: true)
  field(:timeline_id, :stable_id, required: true)

  field(
    :diff_status,
    enum({OrbitalDynamics.Timeline, :capabilities, [], :timeline_diff_statuses}),
    required: true
  )

  field(
    :transition_decision,
    enum({OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions}),
    required: true
  )

  field(:requires_operator_review, :boolean, required: true)

  field(
    :required_operator_action,
    enum({OrbitalDynamics.Timeline, :capabilities, [], :timeline_diff_required_operator_actions}),
    required: true
  )

  field(:reason, :string, required: true)
  field(:changed_fields, list_of(:string), required: true)
  field(:application_status, :string, required: true)

  field(:source_timeline_diff, nested(OrbitalDynamics.Planning.ArtifactFragments.DiffRows),
    required: true
  )

  field(:approval_transition, nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail))
  field(:duplicate_timeline_identity_scope, :string)
  field(:operator_action_reason, :string)
  field(:replacement_activity_id, :stable_id)
  field(:replacement_activity_type, :string)
  field(:replacement_duplicate_activities, list_of(:map))
  field(:replacement_duplicate_activity_count, :integer, min: 0)
  field(:replacement_duplicate_activity_ids, list_of(:stable_id))

  field(
    :replacement_protection_decision,
    nested(OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision)
  )

  field(:selected_activity, :map, schema: %{"additionalProperties" => true})
  field(:selected_activity_source, :string)
  field(:selected_dependency_cycle_activity_ids, list_of(:stable_id))
  field(:selected_dependency_cycle_timeline_ids, list_of(:stable_id))
  field(:selected_dependency_order_violation_activity_ids, list_of(:stable_id))
  field(:selected_dependency_order_violation_timeline_ids, list_of(:stable_id))
  field(:selected_duplicate_dependency_activity_ids, list_of(:stable_id))
  field(:selected_duplicate_dependency_timeline_ids, list_of(:stable_id))
  field(:selected_duplicate_exclusivity_activity_ids, list_of(:stable_id))
  field(:selected_duplicate_exclusivity_timeline_ids, list_of(:stable_id))
  field(:selected_exclusivity_violation_activity_ids, list_of(:stable_id))
  field(:selected_exclusivity_violation_group, :string)
  field(:selected_exclusivity_violation_timeline_ids, list_of(:stable_id))
  field(:selected_missing_dependency_activity_ids, list_of(:stable_id))
  field(:selected_missing_dependency_timeline_ids, list_of(:stable_id))
  field(:selected_self_dependency_activity_ids, list_of(:stable_id))
  field(:selected_self_dependency_timeline_ids, list_of(:stable_id))
  field(:selected_timeline_integrity_issue_count, :integer, min: 0)

  field(
    :selected_timeline_integrity_issue_types,
    list_of(enum({OrbitalDynamics.Timeline, :capabilities, [], :timeline_integrity_issue_types}))
  )

  field(:selected_timeline_integrity_issues, list_of(:map))
  field(:selected_timeline_integrity_status, :string)
  field(:source_activity_id, :stable_id)
  field(:source_activity_type, :string)
  field(:source_duplicate_activities, list_of(:map))
  field(:source_duplicate_activity_count, :integer, min: 0)
  field(:source_duplicate_activity_ids, list_of(:stable_id))

  field(
    :source_protection_decision,
    nested(OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision)
  )

  field(:status_transition, nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail))
  field(:timeline_identity_collision, :boolean)

  field :timeline_revision, :object do
    field(:schema_contract, :string, required: true, const: "timeline_revision.v1")
    field(:identity_scheme, :string, required: true, const: "sha256_canonical_json")
    field(:canonicalization, :string, required: true, const: "timeline_revision_content.v1")

    field(:prior_revision_id, :string,
      required: true,
      pattern: "^(?:timeline_revision\\.sha256:)[0-9a-f]{64}$",
      schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}
    )

    field(:transition_batch_id, :string,
      required: true,
      pattern: "^(?:timeline_transition_batch\\.sha256:)[0-9a-f]{64}$",
      schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}
    )

    field(:replacement_revision_id, :string,
      required: true,
      pattern: "^(?:timeline_revision\\.sha256:)[0-9a-f]{64}$",
      schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}
    )
  end

  field(:transition_decision_reason, :string)
end
