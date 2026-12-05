defmodule OrbitalDynamics.Timeline.ActivityPreconditionSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_activity_precondition_summary.v1",
    family: "timeline_activity_precondition_summary",
    version: 1,
    nested_contracts: []

  schema_contract_field()

  field :model, :string,
    required: true,
    const: "artifact_only_timeline_activity_precondition_summary"

  field :validation_level, :string, required: true, const: "artifact_contract"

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

  field :precondition_status,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :activity_precondition_statuses}),
        required: true

  field :blocked_precondition_count, :integer, required: true, min: 0
  field :review_precondition_count, :integer, required: true, min: 0
  field :blocked_precondition_types, list_of(:string), required: true
  field :review_precondition_types, list_of(:string), required: true

  field :preconditions, list_of(:object), required: true, nullable: true do
    field :type,
          enum({OrbitalDynamics.Timeline, :capabilities, [], :activity_precondition_types}),
          required: true

    field :status,
          enum({OrbitalDynamics.Timeline, :capabilities, [], :activity_precondition_statuses}),
          required: true

    field :field, :string, required: true
    field :reason, :string, required: true
    field :value, :json_term, schema: %{"type" => ["string", "number", "boolean", "object"]}
  end

  field :assumptions, :map,
    required: true,
    nullable: true,
    schema: %{"additionalProperties" => true}

  field :activity_id, :stable_id
  field :timeline_id, :stable_id
  field :activity_type, :string

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :dependency_activity_ids, list_of(:stable_id)
  field :dependency_timeline_ids, list_of(:stable_id)
  field :exclusive_with_activity_ids, list_of(:stable_id)
  field :exclusive_with_timeline_ids, list_of(:stable_id)
  field :allow_overlap, :boolean
  field :invalid_activity_input, :boolean
  field :invalid_activity_input_reason, :string
  field :source_activity, :map, schema: %{"additionalProperties" => true}

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineActivityPreconditionSummaryContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
