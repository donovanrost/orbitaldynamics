defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineActivityPreconditionSummary do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    const: "timeline_activity_precondition_summary.v1"

  field :model, :string,
    required: true,
    const: "artifact_only_timeline_activity_precondition_summary"

  field :validation_level, :string, required: true, const: "artifact_contract"

  field :model_limits,
        list_of(
          enum([
            "artifact_level_only",
            "no_schedule_mutation",
            "no_command_execution",
            "derived_identity_when_no_persistent_timeline_id"
          ])
        ),
        required: true,
        const: [
          "artifact_level_only",
          "no_schedule_mutation",
          "no_command_execution",
          "derived_identity_when_no_persistent_timeline_id"
        ]

  field :precondition_status, enum(["blocked", "clear", "review_required"]), required: true
  field :blocked_precondition_count, :integer, required: true, min: 0
  field :review_precondition_count, :integer, required: true, min: 0
  field :blocked_precondition_types, list_of(:string), required: true
  field :review_precondition_types, list_of(:string), required: true

  field :preconditions, list_of(:object), required: true do
    field :type,
          enum([
            "activity_type_incompatible",
            "activity_type_suppressed",
            "antenna_unavailable",
            "battery_state_of_charge_depleted",
            "command_authority_missing",
            "command_safety_failed",
            "command_safety_unchecked",
            "degraded_mode",
            "downlink_margin_depleted",
            "fuel_margin_depleted",
            "payload_unavailable",
            "power_margin_depleted",
            "resource_block_declared",
            "spacecraft_unavailable",
            "storage_margin_depleted",
            "subsystem_state_required"
          ]),
          required: true

    field :status, enum(["blocked", "clear", "review_required"]), required: true
    field :field, :string, required: true
    field :reason, :string, required: true
    field :value, :json_term, schema: %{"type" => ["string", "number", "boolean", "object"]}
  end

  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}
  field :activity_id, :stable_id
  field :activity_type, :string
  field :allow_overlap, :boolean
  field :dependency_activity_ids, list_of(:stable_id)
  field :dependency_timeline_ids, list_of(:stable_id)
  field :exclusive_with_activity_ids, list_of(:stable_id)
  field :exclusive_with_timeline_ids, list_of(:stable_id)
  field :invalid_activity_input, :boolean
  field :invalid_activity_input_reason, :string
  field :source_activity, :map, schema: %{"additionalProperties" => true}
  field :timeline_id, :stable_id

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end
end
