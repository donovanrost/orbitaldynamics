defmodule OrbitalDynamics.Timeline.DependencyImpactSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_dependency_impact_summary.v1",
    family: "timeline_dependency_impact_summary",
    version: 1,
    nested_contracts: ["timeline_diff_report.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_timeline_dependency_impact_summary"
  field :validation_level, :string, required: true, const: "artifact_contract"
  field :source, :string, required: true, const: "timeline_diff_report.v1"
  field :source_activity_count, :integer, required: true, min: 0
  field :replacement_activity_count, :integer, required: true, min: 0
  field :changed_source_activity_count, :integer, required: true, min: 0
  field :changed_source_timeline_count, :integer, required: true, min: 0
  field :dependency_impact_status, enum(["clear", "review_required"]), required: true
  field :dependent_activity_count, :integer, required: true, min: 0
  field :source_dependent_activity_count, :integer, required: true, min: 0
  field :replacement_dependent_activity_count, :integer, required: true, min: 0
  field :impacted_source_activity_ids, list_of(:stable_id), required: true
  field :impacted_source_timeline_ids, list_of(:stable_id), required: true
  field :dependent_activity_ids, list_of(:stable_id), required: true
  field :dependent_timeline_ids, list_of(:stable_id), required: true
  field :source_dependent_activity_ids, list_of(:stable_id), required: true
  field :source_dependent_timeline_ids, list_of(:stable_id), required: true
  field :replacement_dependent_activity_ids, list_of(:stable_id), required: true
  field :replacement_dependent_timeline_ids, list_of(:stable_id), required: true
  field :impacted_dependency_activity_ids, list_of(:stable_id), required: true
  field :impacted_dependency_timeline_ids, list_of(:stable_id), required: true
  field :impacted_exclusive_with_activity_ids, list_of(:stable_id), required: true
  field :impacted_exclusive_with_timeline_ids, list_of(:stable_id), required: true

  field :dependency_impact_rows, list_of(:object), required: true do
    field :id, :stable_id, required: true
    field :scope, enum(["source", "replacement"]), required: true
    field :dependency_impact_status, enum(["review_required"]), required: true

    field :required_operator_action,
          enum({OrbitalDynamics.Timeline, :capabilities, [], :required_operator_actions}),
          required: true

    field :operator_action_reason,
          enum([
            "dependency_changed_or_removed_source_activity",
            "exclusivity_changed_or_removed_source_activity",
            "dependency_and_exclusivity_changed_or_removed_source_activity"
          ]),
          required: true

    field :activity_id, :stable_id, required: true
    field :timeline_id, :stable_id, required: true
    field :activity_type, :string, required: true
    field :approval_status, :string
    field :dependency_activity_ids, list_of(:stable_id)
    field :dependency_timeline_ids, list_of(:stable_id)
    field :exclusive_with_activity_ids, list_of(:stable_id)
    field :exclusive_with_timeline_ids, list_of(:stable_id)
    field :impacted_dependency_activity_ids, list_of(:stable_id)
    field :impacted_dependency_timeline_ids, list_of(:stable_id)
    field :impacted_exclusive_with_activity_ids, list_of(:stable_id)
    field :impacted_exclusive_with_timeline_ids, list_of(:stable_id)
    field :status, :string
  end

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

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineDependencyImpactSummaryContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits()
      )
end
