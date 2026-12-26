defmodule Orbital.Timeline.TransitionApplicationReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_transition_application_report.v2",
    family: "timeline_transition_application_report",
    version: 2,
    nested_contracts: ["timeline_diff_report.v2", "timeline_revision.v1"]

  schema_contract_field()
  field(:model, :string, required: true, const: "artifact_only_timeline_transition_application")
  field(:source, :string, required: true)
  field(:source_activity_count, :integer, required: true, min: 0)
  field(:replacement_activity_count, :integer, required: true, min: 0)
  field(:application_count, :integer, required: true, min: 0)
  field(:selected_activity_count, :integer, required: true, min: 0)
  field(:review_required_count, :integer, required: true, min: 0)

  field(
    :applications,
    list_of(nested(Orbital.Timeline.ArtifactFragments.TransitionApplications)),
    required: true
  )

  field(:assumptions, :map, required: true)

  field(:application_status_counts, map_of(integer(min: 0)),
    keys: {Orbital.Timeline, :capabilities, [], :transition_application_statuses}
  )

  field(:approval_transition_category_counts, map_of(integer(min: 0)),
    keys: {Orbital.Timeline, :capabilities, [], :approval_transition_categories}
  )

  field(:approval_transition_counts, map_of(integer(min: 0)),
    keys: {Orbital.Timeline, :capabilities, [], :lifecycle_transition_types}
  )

  field(
    :model_limits,
    list_of(enum({Orbital.Timeline, :capabilities, [], :known_limits})),
    const: {:source, {Orbital.Timeline, :capabilities, [], :known_limits}},
    const_message: "must match timeline report model limits"
  )

  field(:preserved_source_count, :integer, min: 0)
  field(:recorded_replacement_count, :integer, min: 0)

  field(:required_operator_action_counts, map_of(integer(min: 0)),
    keys: {Orbital.Timeline, :capabilities, [], :transition_decision_required_operator_actions}
  )

  field(
    :selected_activities,
    list_of(nested(Orbital.Timeline.TransitionApplicationReportSpec.SelectedActivities))
  )

  field(:selected_timeline_integrity_issue_count, :integer, min: 0)

  field(
    :selected_timeline_integrity_issue_types,
    list_of(enum({Orbital.Timeline, :capabilities, [], :timeline_integrity_issue_types}))
  )

  field(:selected_timeline_integrity_review_count, :integer, min: 0)

  field(:status_transition_category_counts, map_of(integer(min: 0)),
    keys: {Orbital.Timeline, :capabilities, [], :status_transition_categories}
  )

  field(:status_transition_counts, map_of(integer(min: 0)),
    keys: {Orbital.Timeline, :capabilities, [], :lifecycle_transition_types}
  )

  field :timeline_revision, :object do
    field(:schema_contract, :string, required: true, const: "timeline_revision.v1")
    field(:identity_scheme, :string, required: true, const: "sha256_canonical_json")
    field(:canonicalization, :string, required: true, const: "timeline_revision_content.v1")

    field(:prior_revision_id, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256("timeline_revision.sha256:"),
      schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}
    )

    field(:transition_batch_id, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256("timeline_transition_batch.sha256:"),
      schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}
    )

    field(:replacement_revision_id, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256("timeline_revision.sha256:"),
      schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}
    )
  end

  field(:transition_decision_counts, map_of(integer(min: 0)),
    keys: {Orbital.Timeline, :capabilities, [], :transition_decisions}
  )

  field(:withheld_review_count, :integer, min: 0)

  # Cross-field checks live in `Checks`; the primitive field checks derived above run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Timeline.TransitionApplicationChecks.validate_timeline_transition_application_report(
        [],
        path,
        artifact
      )
end
