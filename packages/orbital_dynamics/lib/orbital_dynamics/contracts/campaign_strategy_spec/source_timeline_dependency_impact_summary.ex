defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineDependencyImpactSummary do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string, required: true, const: "timeline_dependency_impact_summary.v1"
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

  field :dependency_impact_rows,
        list_of(
          nested(
            OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineDependencyImpact
          )
        ),
        required: true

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
end
