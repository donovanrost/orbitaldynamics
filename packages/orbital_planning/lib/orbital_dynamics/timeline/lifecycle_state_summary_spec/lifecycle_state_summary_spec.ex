defmodule OrbitalDynamics.Timeline.LifecycleStateSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_lifecycle_state_summary.v1",
    family: "timeline_lifecycle_state_summary",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_timeline_lifecycle_state_summary"
  field :source, :string, required: true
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

  field :planned_activity_count, :integer, required: true, min: 0
  field :realized_activity_count, :integer, required: true, min: 0
  field :row_count, :integer, required: true, min: 0
  field :recordable_count, :integer, required: true, min: 0
  field :preserved_count, :integer, required: true, min: 0
  field :review_required_count, :integer, required: true, min: 0
  field :duplicate_timeline_identity_count, :integer, required: true, min: 0
  field :invalid_activity_input_count, :integer, required: true, min: 0
  field :transition_decision_counts, map_of(integer(min: 0)), required: true
  field :required_operator_action_counts, map_of(integer(min: 0)), required: true
  field :import_action_counts, map_of(integer(min: 0)), required: true

  field :rows, list_of(nested(OrbitalDynamics.Timeline.LifecycleStateSummarySpec.Rows)),
    required: true

  field :review_rows, list_of(nested(OrbitalDynamics.Timeline.LifecycleStateSummarySpec.Rows)),
    required: true

  field :assumptions, :map, required: true
  field :planned_status_category_counts, map_of(integer(min: 0))
  field :realized_status_category_counts, map_of(integer(min: 0))
  field :planned_approval_category_counts, map_of(integer(min: 0))
  field :realized_approval_category_counts, map_of(integer(min: 0))
  field :status_transition_category_counts, map_of(integer(min: 0))
  field :approval_transition_category_counts, map_of(integer(min: 0))
  field :recordable_timeline_ids, list_of(:stable_id)
  field :preserved_timeline_ids, list_of(:stable_id)
  field :review_timeline_ids, list_of(:stable_id)
  field :review_activity_ids, list_of(:stable_id)
  field :invalid_activity_input_ids, list_of(:stable_id)
  field :review_timeline_ids_by_required_operator_action, map_of(list_of(:stable_id))
  field :operator_action_reason_counts, map_of(integer(min: 0))
  field :review_timeline_ids_by_operator_action_reason, map_of(list_of(:stable_id))
  field :review_timeline_ids_by_status_transition_category, map_of(list_of(:stable_id))
  field :review_timeline_ids_by_approval_transition_category, map_of(list_of(:stable_id))

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineLifecycleStateSummaryContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
