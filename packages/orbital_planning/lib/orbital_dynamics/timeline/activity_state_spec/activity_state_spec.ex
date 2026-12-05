defmodule OrbitalDynamics.Timeline.ActivityStateSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_activity_state.v1",
    family: "timeline_activity_state",
    version: 1,
    nested_contracts: ["timeline_feedback_report.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_timeline_activity_state"
  field :validation_level, :string, required: true, const: "artifact_contract"

  field :state_status,
        enum(["empty", "review_required", "matched", "planned_only", "realized_only"]),
        required: true

  field :row_count, :integer, required: true, min: 0

  field :status_counts, map_of(integer(min: 0)),
    required: true,
    keys: ["matched", "planned_only", "realized_only"]

  field :feedback_kind_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :operational_kinds}

  field :match_strategy_counts, map_of(integer(min: 0)),
    required: true,
    keys: [
      "activity_id",
      "ambiguous_timeline_id",
      "planned_activity_id",
      "timeline_id",
      "unmatched_planned",
      "unmatched_realized"
    ]

  field :cadence_import_status_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :cadence_import_statuses}

  field :planned_protection_decision_counts, map_of(integer(min: 0)),
    required: true,
    keys: ["mutable", "preserve", "review_change"]

  field :review_required, :boolean, required: true
  field :review_activity_ids, list_of(:stable_id), required: true
  field :rows, list_of(nested(OrbitalDynamics.Timeline.ActivityStateSpec.Rows)), required: true

  field :assumptions, :object, required: true do
    field :artifact_only, :boolean, required: true, const: true
    field :no_schedule_mutation, :boolean, required: true, const: true
    field :no_command_execution, :boolean, required: true, const: true
  end

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.TimelineCapabilityContext,
             :timeline_feedback_report_model_limits, []}
          )
        ),
        required: true,
        const:
          {:source,
           {OrbitalDynamics.Contracts.TimelineCapabilityContext,
            :timeline_feedback_report_model_limits, []}},
        const_message: "must match timeline activity state model limits"

  field :activity_id, :stable_id
  field :activity_ids, list_of(:stable_id)
  field :feedback_kind, enum({OrbitalDynamics.Timeline, :capabilities, [], :operational_kinds})
  field :feedback_status, :string
  field :approval_transition, nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail)

  field :match_strategy,
        enum([
          "activity_id",
          "ambiguous_timeline_id",
          "planned_activity_id",
          "timeline_id",
          "unmatched_planned",
          "unmatched_realized"
        ])

  field :planned_approval_category, :string
  field :planned_approval_status, :string
  field :planned_executed, :boolean
  field :planned_locked, :boolean
  field :planned_protection_category, :string
  field :planned_protection_decision, enum(["mutable", "preserve", "review_change"])
  field :planned_protection_reason, :string
  field :planned_status, :string
  field :planned_status_category, :string
  field :planned_timeline_id, :stable_id
  field :realized_approval_category, :string
  field :realized_approval_status, :string
  field :realized_executed, :boolean
  field :realized_locked, :boolean
  field :realized_provider_counts, map_of(integer(min: 0))

  field :realized_protection_decision,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision)

  field :realized_source_quality_counts, map_of(integer(min: 0))
  field :realized_status, :string
  field :realized_status_category, :string
  field :realized_timeline_id, :stable_id
  field :realized_trust_boundaries, list_of(:string)
  field :realized_trust_boundary_status, :string

  field :source_activity_context,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ActivityContext)

  field :source_protection_decision,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ProtectionDecision)

  field :realized_activity_context,
        nested(OrbitalDynamics.Planning.ArtifactFragments.ActivityContext)

  field :status_transition, nested(OrbitalDynamics.Planning.ArtifactFragments.TransitionDetail)
  field :timeline_id, :stable_id

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineActivityStateContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_feedback_report_model_limits()
      )
end
