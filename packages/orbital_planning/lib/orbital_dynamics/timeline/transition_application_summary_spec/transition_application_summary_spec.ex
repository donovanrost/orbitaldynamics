defmodule OrbitalDynamics.Timeline.TransitionApplicationSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_transition_application_summary.v1",
    family: "timeline_transition_application_summary",
    version: 1,
    nested_contracts: ["timeline_revision.v1", "timeline_transition_application_report.v1"]

  schema_contract_field()

  field :model, :string,
    required: true,
    const: "artifact_only_timeline_transition_application_summary"

  field :validation_level, :string, required: true, const: "artifact_contract"

  field :source_artifact_type, :string,
    required: true,
    const: "timeline_transition_application_report.v1"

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
          enum({OrbitalDynamics.Timeline, :capabilities, [], :timeline_integrity_issue_types})
        ),
        required: true

  field :application_status_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :transition_application_statuses}

  field :transition_decision_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions}

  field :required_operator_action_counts, map_of(integer(min: 0)),
    required: true,
    keys:
      {OrbitalDynamics.Timeline, :capabilities, [],
       :transition_decision_required_operator_actions}

  field :status_transition_category_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :status_transition_categories}

  field :approval_transition_category_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :approval_transition_categories}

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
        list_of(nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionApplications)),
        required: true

  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.TimelineCapabilityContext, :timeline_report_model_limits,
             []}
          )
        ),
        required: true,
        const:
          {:source,
           {OrbitalDynamics.Contracts.TimelineCapabilityContext, :timeline_report_model_limits,
            []}},
        const_message: "must match timeline report model limits"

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

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineTransitionValidation.validate_timeline_transition_application_summary(
        [],
        path,
        artifact
      )
end
