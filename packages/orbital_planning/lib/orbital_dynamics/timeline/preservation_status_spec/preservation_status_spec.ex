defmodule OrbitalDynamics.Timeline.PreservationStatusSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_preservation_status.v1",
    family: "timeline_preservation_status",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_lifecycle_preservation_status"

  field :timeline_preservation_status,
        enum(["clear", "preservation_required", "review_required"]), required: true

  field :requires_preservation, :boolean, required: true
  field :requires_operator_review, :boolean, required: true
  field :activity_id, :stable_id, required: true
  field :protection_decision, :string, required: true
  field :protection_category, :string, required: true
  field :protection_reason, :string, required: true

  field :assumptions, :object, required: true do
    field :execution_boundary, :string,
      required: true,
      const: "artifact_only_no_schedule_mutation"

    field :scope, :string,
      required: true,
      const: "single_activity_lifecycle_preservation_preflight"
  end

  field :timeline_id, :stable_id
  field :status, :string
  field :approval_status, :string
  field :locked, :boolean
  field :approved, :boolean

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :invalid_activity_input, :boolean
  field :invalid_activity_input_reason, :map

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
      OrbitalDynamics.Contracts.TimelinePreservationContracts.validate_status(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
