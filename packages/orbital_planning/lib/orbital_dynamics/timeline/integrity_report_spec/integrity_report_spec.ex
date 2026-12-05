defmodule OrbitalDynamics.Timeline.IntegrityReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_integrity_report.v1",
    family: "timeline_integrity_report",
    version: 1,
    nested_contracts: ["operational_timeline_report.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_timeline_integrity_summary"
  field :validation_level, :string, required: true, const: "artifact_contract"
  field :source, :string, required: true
  field :activity_count, :integer, required: true, min: 0
  field :valid_activity_count, :integer, required: true, min: 0
  field :invalid_activity_input_count, :integer, required: true, min: 0
  field :timeline_integrity_status, enum(["clear", "review_required"]), required: true
  field :timeline_integrity_review_count, :integer, required: true, min: 0
  field :timeline_integrity_issue_count, :integer, required: true, min: 0

  field :timeline_integrity_issue_types,
        list_of(
          enum({OrbitalDynamics.Timeline, :capabilities, [], :timeline_integrity_issue_types})
        ),
        required: true

  field :timeline_integrity_issue_type_counts, map_of(integer(min: 0)), required: true
  field :required_operator_action_counts, map_of(integer(min: 0)), required: true
  field :operator_action_reason_counts, map_of(integer(min: 0)), required: true
  field :dependency_issue_count, :integer, required: true, min: 0
  field :exclusivity_issue_count, :integer, required: true, min: 0
  field :review_activity_ids, list_of(:stable_id), required: true
  field :review_timeline_ids, list_of(:stable_id), required: true
  field :review_activity_ids_by_issue_type, map_of(list_of(:stable_id)), required: true
  field :review_timeline_ids_by_issue_type, map_of(list_of(:stable_id)), required: true

  field :review_activity_ids_by_required_operator_action, map_of(list_of(:stable_id)),
    required: true

  field :review_timeline_ids_by_required_operator_action, map_of(list_of(:stable_id)),
    required: true

  field :review_activity_ids_by_operator_action_reason, map_of(list_of(:stable_id)),
    required: true

  field :review_timeline_ids_by_operator_action_reason, map_of(list_of(:stable_id)),
    required: true

  field :dependency_review_activity_ids, list_of(:stable_id), required: true
  field :dependency_review_timeline_ids, list_of(:stable_id), required: true
  field :exclusivity_review_activity_ids, list_of(:stable_id), required: true
  field :exclusivity_review_timeline_ids, list_of(:stable_id), required: true
  field :invalid_activity_input_ids, list_of(:stable_id), required: true
  field :missing_dependency_activity_ids, list_of(:stable_id), required: true
  field :missing_dependency_timeline_ids, list_of(:stable_id), required: true
  field :self_dependency_activity_ids, list_of(:stable_id), required: true
  field :self_dependency_timeline_ids, list_of(:stable_id), required: true
  field :duplicate_dependency_activity_ids, list_of(:stable_id), required: true
  field :duplicate_dependency_timeline_ids, list_of(:stable_id), required: true
  field :duplicate_exclusivity_activity_ids, list_of(:stable_id), required: true
  field :duplicate_exclusivity_timeline_ids, list_of(:stable_id), required: true
  field :dependency_cycle_activity_ids, list_of(:stable_id), required: true
  field :dependency_cycle_timeline_ids, list_of(:stable_id), required: true
  field :dependency_order_violation_activity_ids, list_of(:stable_id), required: true
  field :dependency_order_violation_timeline_ids, list_of(:stable_id), required: true
  field :exclusivity_violation_activity_ids, list_of(:stable_id), required: true
  field :exclusivity_violation_timeline_ids, list_of(:stable_id), required: true

  field :rows,
        list_of(nested(OrbitalDynamics.Planning.ArtifactFragments.OperationalTimelineRows)),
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

  field :id, :stable_id
  field :provenance, :map

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineIntegrityReportContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
