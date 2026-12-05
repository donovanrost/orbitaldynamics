defmodule OrbitalDynamics.Timeline.ActivityLifecycleStateSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_activity_lifecycle_state.v1",
    family: "timeline_activity_lifecycle_state",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_timeline_activity_lifecycle_state"
  field :validation_level, :string, required: true, const: "artifact_contract"
  field :activity_id, :stable_id, required: true
  field :timeline_id, :stable_id, required: true

  field :transition_decision,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions}), required: true

  field :review_required, :boolean, required: true
  field :required_operator_action, :string, required: true
  field :required_operator_actions, list_of(:string), required: true
  field :import_action, :string, required: true

  field :assumptions, :object, required: true do
    field :artifact_only, :boolean, required: true, const: true
    field :no_schedule_mutation, :boolean, required: true, const: true
    field :no_operator_authority_grant, :boolean, required: true, const: true
    field :no_cadence_import, :boolean, required: true, const: true
    field :no_command_execution, :boolean, required: true, const: true
  end

  field :planned_activity_id, :stable_id
  field :realized_activity_id, :stable_id
  field :planned_timeline_id, :stable_id
  field :realized_timeline_id, :stable_id
  field :planned_status, :string
  field :realized_status, :string
  field :planned_status_category, :string
  field :realized_status_category, :string
  field :planned_approval_status, :string
  field :realized_approval_status, :string
  field :planned_approval_category, :string
  field :realized_approval_category, :string
  field :planned_locked, :boolean
  field :realized_locked, :boolean
  field :planned_executed, :boolean
  field :realized_executed, :boolean
  field :status_transition, nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail)
  field :approval_transition, nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail)

  field :status_transition_decision,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions})

  field :approval_transition_decision,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions})

  field :operator_action_reasons, list_of(:string)

  field :planned_protection_decision,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision)

  field :realized_protection_decision,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision)

  field :invalid_activity_input, :boolean
  field :invalid_activity_input_count, :integer, min: 0
  field :invalid_activity_input_reasons, list_of(:string)

  field :planned_activity_context,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ActivityContext)

  field :realized_activity_context,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ActivityContext)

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

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineActivityLifecycleStateContracts.validate_lifecycle_state(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
