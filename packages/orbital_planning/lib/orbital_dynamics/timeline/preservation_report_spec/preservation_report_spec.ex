defmodule OrbitalDynamics.Timeline.PreservationReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_preservation_report.v1",
    family: "timeline_preservation_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_lifecycle_preservation_summary"
  field :source, :string, required: true
  field :activity_count, :integer, required: true, min: 0
  field :mutable_activity_count, :integer, required: true, min: 0
  field :preserve_activity_count, :integer, required: true, min: 0
  field :review_change_activity_count, :integer, required: true, min: 0
  field :preservation_sensitive_activity_count, :integer, required: true, min: 0

  field :timeline_preservation_status,
        enum(["clear", "preservation_required", "review_required"]), required: true

  field :protection_decision_counts, map_of(integer(min: 0)), required: true
  field :protection_category_counts, map_of(integer(min: 0)), required: true
  field :protection_reason_counts, map_of(integer(min: 0)), required: true
  field :preserve_activity_ids, list_of(:stable_id), required: true
  field :preserve_timeline_ids, list_of(:stable_id), required: true
  field :review_change_activity_ids, list_of(:stable_id), required: true
  field :review_change_timeline_ids, list_of(:stable_id), required: true
  field :mutable_activity_ids, list_of(:stable_id), required: true
  field :preservation_sensitive_activity_ids, list_of(:stable_id), required: true
  field :preservation_sensitive_timeline_ids, list_of(:stable_id), required: true
  field :activity_id_sets_by_protection_decision, map_of(list_of(:stable_id)), required: true
  field :timeline_id_sets_by_protection_decision, map_of(list_of(:stable_id)), required: true
  field :activity_id_sets_by_protection_category, map_of(list_of(:stable_id)), required: true
  field :timeline_id_sets_by_protection_category, map_of(list_of(:stable_id)), required: true
  field :activity_id_sets_by_protection_reason, map_of(list_of(:stable_id)), required: true
  field :timeline_id_sets_by_protection_reason, map_of(list_of(:stable_id)), required: true

  field :rows, list_of(:object), required: true do
    field :activity_id, :stable_id
    field :approval_status, :string
    field :approved, :boolean
    field :invalid_activity_input, :boolean
    field :invalid_activity_input_reason, :string
    field :locked, :boolean
    field :protection_category, :string
    field :protection_decision, :string
    field :reason, :string
    field :status, :string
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

  field :assumptions, :object, required: true do
    field :execution_boundary, :string,
      required: true,
      const: "artifact_only_no_schedule_mutation"

    field :scope, :string,
      required: true,
      const: "lifecycle_lock_approval_and_executed_preservation_review"
  end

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
      OrbitalDynamics.Contracts.TimelinePreservationContracts.validate_report(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
