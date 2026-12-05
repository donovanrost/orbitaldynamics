defmodule OrbitalDynamics.Timeline.DiffReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_diff_report.v1",
    family: "timeline_diff_report",
    version: 1,
    nested_contracts: ["operational_timeline_report.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "timeline_identity_activity_diff"
  field :source, :string, required: true
  field :source_activity_count, :integer, required: true, min: 0
  field :replacement_activity_count, :integer, required: true, min: 0
  field :row_count, :integer, required: true, min: 0
  field :added_count, :integer, required: true, min: 0
  field :removed_count, :integer, required: true, min: 0
  field :changed_count, :integer, required: true, min: 0
  field :unchanged_count, :integer, required: true, min: 0
  field :review_required_count, :integer, required: true, min: 0

  field :rows, list_of(nested(OrbitalDynamics.Planning.ArtifactFragments.DiffRows)),
    required: true

  field :assumptions, :map, required: true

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

  field :diff_status_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :timeline_diff_statuses}

  field :required_operator_action_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :timeline_diff_required_operator_actions}

  field :transition_decision_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions}

  field :changed_field_counts, map_of(integer(min: 0))

  field :status_transition_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :lifecycle_transition_types}

  field :approval_transition_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :lifecycle_transition_types}

  field :status_transition_category_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :status_transition_categories}

  field :approval_transition_category_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :approval_transition_categories}

  field :valid_source_activity_count, :integer, min: 0
  field :valid_replacement_activity_count, :integer, min: 0
  field :invalid_source_activity_input_count, :integer, min: 0
  field :invalid_replacement_activity_input_count, :integer, min: 0
  field :invalid_source_activity_input_ids, list_of(:stable_id)
  field :invalid_replacement_activity_input_ids, list_of(:stable_id)
  field :duplicate_timeline_identity_count, :integer, min: 0
  field :duplicate_source_timeline_identity_count, :integer, min: 0
  field :duplicate_replacement_timeline_identity_count, :integer, min: 0

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineDiffReportContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
