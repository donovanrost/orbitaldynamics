defmodule OrbitalDynamics.Timeline.LifecycleStateSummarySpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :rank, :integer, required: true, min: 1
  field :timeline_id, :stable_id, required: true

  field :transition_decision,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions}), required: true

  field :review_required, :boolean, required: true
  field :required_operator_action, :string, required: true
  field :import_action, :string, required: true
  field :activity_id, :stable_id
  field :approval_transition, nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail)

  field :approval_transition_decision,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions})

  field :assumptions, :map, schema: %{"additionalProperties" => true}
  field :invalid_activity_input, :boolean
  field :invalid_activity_input_count, :integer, min: 0
  field :invalid_activity_input_reasons, list_of(:string)
  field :model, :string, const: "artifact_only_timeline_activity_lifecycle_state"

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

  field :operator_action_reasons, list_of(:string)

  field :planned_activity_context,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ActivityContext)

  field :planned_activity_id, :stable_id
  field :planned_activity_ids, list_of(:stable_id)
  field :planned_approval_category, :string
  field :planned_approval_status, :string
  field :planned_duplicate_activity_count, :integer, min: 0
  field :planned_executed, :boolean
  field :planned_locked, :boolean

  field :planned_protection_decision,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision)

  field :planned_status, :string
  field :planned_status_category, :string
  field :planned_timeline_id, :stable_id

  field :realized_activity_context,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ActivityContext)

  field :realized_activity_id, :stable_id
  field :realized_activity_ids, list_of(:stable_id)
  field :realized_approval_category, :string
  field :realized_approval_status, :string
  field :realized_duplicate_activity_count, :integer, min: 0
  field :realized_executed, :boolean
  field :realized_locked, :boolean

  field :realized_protection_decision,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision)

  field :realized_status, :string
  field :realized_status_category, :string
  field :realized_timeline_id, :stable_id
  field :required_operator_actions, list_of(:string)
  field :schema_contract, :string, const: "timeline_activity_lifecycle_state.v1"
  field :status_transition, nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail)

  field :status_transition_decision,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :transition_decisions})

  field :timeline_identity_collision, :boolean
  field :validation_level, :string, const: "artifact_contract"
end
