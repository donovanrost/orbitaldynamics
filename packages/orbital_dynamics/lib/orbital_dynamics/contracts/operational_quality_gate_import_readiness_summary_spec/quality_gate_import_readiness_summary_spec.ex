defmodule OrbitalDynamics.OperationalReadiness.QualityGateImportReadinessSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "operational_quality_gate_import_readiness_summary.v1",
    family: "operational_quality_gate_import_readiness_summary",
    version: 1,
    nested_contracts: ["quality_gate_report.v1"]

  schema_contract_field()

  field :model, :string,
    required: true,
    const: "artifact_only_quality_gate_import_readiness_summary"

  field :source, enum(["quality_gate_report.v1"]), required: true
  field :source_artifact_type, :string, required: true
  field :source_artifact_id, :stable_id, required: true
  field :source_quality_gate_report_id, :stable_id, required: true
  field :source_readiness_report_id, :stable_id, required: true
  field :import_readiness_row_count, :integer, required: true, min: 0
  field :ready_for_import_count, :integer, required: true, min: 0
  field :manifest_review_required_count, :integer, required: true, min: 0
  field :blocked_import_count, :integer, required: true, min: 0
  field :missing_import_count, :integer, required: true, min: 0
  field :invalid_cadence_import_count, :integer, required: true, min: 0
  field :current_freshness_count, :integer, required: true, min: 0
  field :stale_freshness_count, :integer, required: true, min: 0
  field :unknown_freshness_count, :integer, required: true, min: 0
  field :freshness_status_counts, map_of(integer(min: 0)), required: true
  field :freshness_status_ids, list_of(:string), required: true
  field :import_status_counts, map_of(integer(min: 0)), required: true
  field :import_status_ids, list_of(:string), required: true
  field :cadence_import_status_counts, map_of(integer(min: 0)), required: true
  field :cadence_import_status_ids, list_of(:string), required: true
  field :freshness_review_required, :boolean, required: true
  field :import_preparation_required, :boolean, required: true
  field :import_blocked, :boolean, required: true
  field :quality_gate_row_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :quality_gate_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :review_required_quality_gate_row_ids, list_of(:string), required: true
  field :blocked_quality_gate_row_ids, list_of(:string), required: true
  field :ready_quality_gate_row_ids, list_of(:string), required: true
  field :stale_or_unknown_freshness_quality_gate_row_ids, list_of(:string), required: true
  field :import_preparation_quality_gate_row_ids, list_of(:string), required: true
  field :blocked_import_quality_gate_row_ids, list_of(:string), required: true
  field :import_readiness_gate_ids, list_of(:string), required: true
  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
             :quality_gate_import_readiness_summary_model_limits, []}
          )
        ),
        required: true,
        const:
          {:source,
           {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
            :quality_gate_import_readiness_summary_model_limits, []}},
        const_message: "must match quality gate import-readiness summary model limits"

  field :analysis_only_quality_gate_row_ids, list_of(:stable_id)
  field :publication_status_counts, map_of(integer(min: 0))
  field :downstream_invalidation_status_counts, map_of(integer(min: 0))
  field :downstream_invalidation_reason_counts, map_of(integer(min: 0))
  field :dependency_impact_status_counts, map_of(integer(min: 0))
  field :publication_authority_counts, map_of(integer(min: 0))
  field :source_artifact_type_counts, map_of(integer(min: 0))
  field :publication_ids, list_of(:string)
  field :source_artifact_ids, list_of(:string)
  field :supersedes_artifact_ids, list_of(:string)
  field :downstream_product_ids, list_of(:string)
  field :invalidated_downstream_product_ids, list_of(:string)
  field :invalidated_downstream_product_ids_by_reason, map_of(list_of(:stable_id))
  field :dependency_impact_row_count, :integer, min: 0
  field :impacted_dependency_activity_ids, list_of(:string)
  field :impacted_dependency_timeline_ids, list_of(:string)
  field :impacted_exclusive_with_activity_ids, list_of(:string)
  field :impacted_exclusive_with_timeline_ids, list_of(:string)
  field :timeline_diff_row_count, :integer, min: 0
  field :timeline_diff_changed_count, :integer, min: 0
  field :timeline_diff_review_required_count, :integer, min: 0
  field :changed_field_counts, map_of(integer(min: 0))
  field :changed_timeline_ids, list_of(:string)
  field :review_timeline_ids, list_of(:string)
  field :timeline_ids_by_changed_field, map_of(list_of(:stable_id))

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field and replay checks still live in
  # the hand-written validator. Primitive field checks are derived above and run first, so this
  # only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.OperationalReadinessValidation.validate_operational_quality_gate_import_readiness_summary(
        [],
        path,
        artifact
      )
end
