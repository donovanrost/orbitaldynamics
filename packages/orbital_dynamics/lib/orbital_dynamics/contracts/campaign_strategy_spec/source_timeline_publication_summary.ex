defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelinePublicationSummary do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string, required: true, const: "timeline_publication_summary.v2"
  field :model, :string, required: true, const: "artifact_only_timeline_publication_summary"
  field :validation_level, :string, required: true, const: "artifact_contract"
  field :source, :string, required: true
  field :publication_id, :stable_id, required: true
  field :publication_sequence, :integer, required: true, min: 0

  field :publication_status,
        enum(["published", "published_with_downstream_invalidations", "review_required"]),
        required: true

  field :publication_authority, :stable_id, required: true
  field :source_artifact_id, :stable_id, required: true
  field :source_artifact_type, :string, required: true, min: 1
  field :supersedes_artifact_ids, list_of(:stable_id), required: true
  field :downstream_product_ids, list_of(:stable_id), required: true
  field :invalidated_downstream_product_ids, list_of(:stable_id), required: true

  field :dependency_impact_status, enum(["clear", "not_evaluated", "review_required"]),
    required: true

  field :dependency_impact_row_count, :integer, required: true, min: 0
  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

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

  field :changed_field_counts, map_of(integer(min: 0))
  field :changed_timeline_ids, list_of(:stable_id)
  field :dependent_activity_ids, list_of(:stable_id)
  field :dependent_timeline_ids, list_of(:stable_id)
  field :downstream_invalidation_reason_counts, map_of(integer(min: 0))
  field :downstream_invalidation_status, enum(["clear", "invalidated"])
  field :impacted_dependency_activity_ids, list_of(:stable_id)
  field :impacted_dependency_timeline_ids, list_of(:stable_id)
  field :impacted_exclusive_with_activity_ids, list_of(:stable_id)
  field :impacted_exclusive_with_timeline_ids, list_of(:stable_id)
  field :impacted_source_activity_ids, list_of(:stable_id)
  field :impacted_source_timeline_ids, list_of(:stable_id)
  field :invalidated_downstream_product_ids_by_reason, map_of(list_of(:stable_id))
  field :replacement_dependent_activity_ids, list_of(:stable_id)
  field :replacement_dependent_timeline_ids, list_of(:stable_id)
  field :review_timeline_ids, list_of(:stable_id)
  field :source_dependent_activity_ids, list_of(:stable_id)
  field :source_dependent_timeline_ids, list_of(:stable_id)

  field :source_timeline_dependency_impact_summary,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineDependencyImpactSummary
        )

  field :source_timeline_diff_summary,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineDiffSummary)

  field :timeline_diff_changed_count, :integer, min: 0
  field :timeline_diff_review_required_count, :integer, min: 0
  field :timeline_diff_row_count, :integer, min: 0
  field :timeline_ids_by_changed_field, map_of(list_of(:stable_id))
end
