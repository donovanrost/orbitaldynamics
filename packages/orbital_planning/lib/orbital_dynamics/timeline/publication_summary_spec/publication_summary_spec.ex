defmodule OrbitalDynamics.Timeline.PublicationSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_publication_summary.v1",
    family: "timeline_publication_summary",
    version: 1,
    nested_contracts: ["timeline_dependency_impact_summary.v1", "timeline_diff_summary.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_timeline_publication_summary"
  field :validation_level, :string, required: true, const: "artifact_contract"
  field :source, :string, required: true
  field :publication_id, :stable_id, required: true
  field :publication_sequence, :integer, required: true, min: 0

  field :publication_status,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :publication_statuses}), required: true

  field :publication_authority, :stable_id, required: true
  field :source_artifact_id, :stable_id, required: true
  field :source_artifact_type, :string, required: true, min: 1
  field :supersedes_artifact_ids, list_of(:stable_id), required: true
  field :downstream_product_ids, list_of(:stable_id), required: true
  field :invalidated_downstream_product_ids, list_of(:stable_id), required: true

  field :dependency_impact_status,
        enum(
          {OrbitalDynamics.Timeline, :capabilities, [], :publication_dependency_impact_statuses}
        ),
        required: true

  field :dependency_impact_row_count, :integer, required: true, min: 0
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

  field :source_timeline_dependency_impact_summary, :object do
    field :schema_contract, :string,
      required: true,
      const: "timeline_dependency_impact_summary.v1"

    field :model, :string,
      required: true,
      const: "artifact_only_timeline_dependency_impact_summary"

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
  end

  field :impacted_source_activity_ids, list_of(:stable_id)
  field :impacted_source_timeline_ids, list_of(:stable_id)
  field :dependent_activity_ids, list_of(:stable_id)
  field :dependent_timeline_ids, list_of(:stable_id)
  field :source_dependent_activity_ids, list_of(:stable_id)
  field :source_dependent_timeline_ids, list_of(:stable_id)
  field :replacement_dependent_activity_ids, list_of(:stable_id)
  field :replacement_dependent_timeline_ids, list_of(:stable_id)
  field :impacted_dependency_activity_ids, list_of(:stable_id)
  field :impacted_dependency_timeline_ids, list_of(:stable_id)
  field :impacted_exclusive_with_activity_ids, list_of(:stable_id)
  field :impacted_exclusive_with_timeline_ids, list_of(:stable_id)

  field :source_timeline_diff_summary,
        nested(OrbitalDynamics.Timeline.PublicationSummarySpec.SourceTimelineDiffSummary)

  field :downstream_invalidation_status, enum(["clear", "invalidated"])
  field :downstream_invalidation_reason_counts, map_of(integer(min: 0))
  field :invalidated_downstream_product_ids_by_reason, map_of(list_of(:stable_id))
  field :timeline_diff_row_count, :integer, min: 0
  field :timeline_diff_changed_count, :integer, min: 0
  field :timeline_diff_review_required_count, :integer, min: 0
  field :changed_field_counts, map_of(integer(min: 0))
  field :changed_timeline_ids, list_of(:stable_id)
  field :review_timeline_ids, list_of(:stable_id)
  field :timeline_ids_by_changed_field, map_of(list_of(:stable_id))

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.Contracts.TimelinePublicationSummaryContracts.validate([], path, artifact)
end
