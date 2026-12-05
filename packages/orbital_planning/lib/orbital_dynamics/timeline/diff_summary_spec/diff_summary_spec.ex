defmodule OrbitalDynamics.Timeline.DiffSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_diff_summary.v1",
    family: "timeline_diff_summary",
    version: 1,
    nested_contracts: ["timeline_diff_report.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_timeline_diff_summary"
  field :validation_level, :string, required: true, const: "artifact_contract"
  field :source_artifact_type, :string, required: true, const: "timeline_diff_report.v1"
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
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :timeline_diff_statuses}

  field :transition_decision_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions}

  field :required_operator_action_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :timeline_diff_required_operator_actions}

  field :changed_field_counts, map_of(integer(min: 0)), required: true

  field :status_transition_category_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :status_transition_categories}

  field :approval_transition_category_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :approval_transition_categories}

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

  field :review_rows, list_of(nested(OrbitalDynamics.Planning.ArtifactFragments.DiffRows)),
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

  field :duplicate_timeline_identity_count, :integer, min: 0
  field :invalid_source_activity_input_count, :integer, min: 0
  field :invalid_replacement_activity_input_count, :integer, min: 0

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineDiffSummaryContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
