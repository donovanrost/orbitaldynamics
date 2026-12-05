defmodule OrbitalDynamics.Timeline.TransitionApplicationReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_transition_application_report.v1",
    family: "timeline_transition_application_report",
    version: 1,
    nested_contracts: ["timeline_diff_report.v1", "timeline_revision.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_timeline_transition_application"
  field :source, :string, required: true
  field :source_activity_count, :integer, required: true, min: 0
  field :replacement_activity_count, :integer, required: true, min: 0
  field :application_count, :integer, required: true, min: 0
  field :selected_activity_count, :integer, required: true, min: 0
  field :review_required_count, :integer, required: true, min: 0

  field :applications,
        list_of(nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionApplications)),
        required: true

  field :assumptions, :map, required: true

  field :application_status_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :transition_application_statuses}

  field :approval_transition_category_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :approval_transition_categories}

  field :approval_transition_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :lifecycle_transition_types}

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.TimelineCapabilityContext, :timeline_report_model_limits,
             []}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Contracts.TimelineCapabilityContext, :timeline_report_model_limits,
            []}},
        const_message: "must match timeline report model limits"

  field :preserved_source_count, :integer, min: 0
  field :recorded_replacement_count, :integer, min: 0

  field :required_operator_action_counts, map_of(integer(min: 0)),
    keys:
      {OrbitalDynamics.Timeline, :capabilities, [],
       :transition_decision_required_operator_actions}

  field :selected_activities,
        list_of(
          nested(OrbitalDynamics.Timeline.TransitionApplicationReportSpec.SelectedActivities)
        )

  field :selected_timeline_integrity_issue_count, :integer, min: 0

  field :selected_timeline_integrity_issue_types,
        list_of(
          enum({OrbitalDynamics.Timeline, :capabilities, [], :timeline_integrity_issue_types})
        )

  field :selected_timeline_integrity_review_count, :integer, min: 0

  field :status_transition_category_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :status_transition_categories}

  field :status_transition_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :lifecycle_transition_types}

  field :timeline_revision, :object do
    field :schema_contract, :string, required: true, const: "timeline_revision.v1"
    field :identity_scheme, :string, required: true, const: "sha256_canonical_json"
    field :canonicalization, :string, required: true, const: "timeline_revision_content.v1"

    field :prior_revision_id, :string,
      required: true,
      pattern: "^(?:timeline_revision\\.sha256:)[0-9a-f]{64}$",
      schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}

    field :transition_batch_id, :string,
      required: true,
      pattern: "^(?:timeline_transition_batch\\.sha256:)[0-9a-f]{64}$",
      schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}

    field :replacement_revision_id, :string,
      required: true,
      pattern: "^(?:timeline_revision\\.sha256:)[0-9a-f]{64}$",
      schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}
  end

  field :transition_decision_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions}

  field :withheld_review_count, :integer, min: 0

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineTransitionValidation.validate_timeline_transition_application_report(
        [],
        path,
        artifact
      )
end
