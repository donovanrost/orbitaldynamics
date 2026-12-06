defmodule OrbitalDynamics.CampaignPlanner.QualityGateReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :rank, :integer, required: true, min: 1

  field :gate_id,
        enum([
          "source_contract",
          "operational_mode",
          "adapter_boundary",
          "mission_policy",
          "operator_training",
          "resource_availability",
          "operator_review",
          "scheduler_handoff"
        ]),
        required: true

  field :status, enum(["passed", "review_required", "analysis_only", "blocked"]), required: true

  field :classification, enum(["importable", "review_only", "analysis_only", "blocked"]),
    required: true

  field :reason, :string, required: true

  field :adapter_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]

  field :adapter_context_count, :integer, min: 0
  field :adapter_trust_boundary_declared_count, :integer, min: 0
  field :adapter_trust_boundary_missing_count, :integer, min: 0
  field :adapter_trust_boundary_untrusted_count, :integer, min: 0

  field :analysis_mode,
        enum([
          "analysis_only",
          "simulation",
          "rehearsal",
          "trade_study",
          "training",
          "not_for_execution"
        ])

  field :analysis_mode_source, :string
  field :blocked_import_count, :integer, min: 0
  field :scheduler_handoff_status_counts, map_of(integer(min: 0))
  field :changed_field_counts, map_of(integer(min: 0))
  field :changed_timeline_ids, list_of(:stable_id)
  field :current_freshness_count, :integer, min: 0
  field :dependency_impact_row_count, :integer, min: 0
  field :dependency_impact_status_counts, map_of(integer(min: 0))
  field :dependent_activity_ids, list_of(:stable_id)
  field :dependent_timeline_ids, list_of(:stable_id)
  field :downstream_invalidation_reason_counts, map_of(integer(min: 0))
  field :downstream_invalidation_status_counts, map_of(integer(min: 0))
  field :downstream_product_ids, list_of(:stable_id)
  field :freshness_status_counts, map_of(integer(min: 0))
  field :impacted_dependency_activity_ids, list_of(:stable_id)
  field :impacted_dependency_timeline_ids, list_of(:stable_id)
  field :impacted_exclusive_with_activity_ids, list_of(:stable_id)
  field :impacted_exclusive_with_timeline_ids, list_of(:stable_id)
  field :impacted_source_activity_ids, list_of(:stable_id)
  field :impacted_source_timeline_ids, list_of(:stable_id)
  field :import_status_counts, map_of(integer(min: 0))
  field :invalid_scheduler_handoff_count, :integer, min: 0
  field :invalidated_downstream_product_ids, list_of(:stable_id)
  field :invalidated_downstream_product_ids_by_reason, map_of(list_of(:stable_id))
  field :manifest_review_required_count, :integer, min: 0
  field :missing_import_count, :integer, min: 0
  field :operator_training_requirement_count, :integer, min: 0
  field :operator_training_requirement_counts, map_of(integer(min: 0))
  field :publication_authority_counts, map_of(integer(min: 0))
  field :publication_ids, list_of(:stable_id)
  field :publication_status_counts, map_of(integer(min: 0))
  field :ready_for_import_count, :integer, min: 0
  field :replacement_dependent_activity_ids, list_of(:stable_id)
  field :replacement_dependent_timeline_ids, list_of(:stable_id)
  field :required_certification_ids, list_of(:string)
  field :required_operator_roles, list_of(:string)
  field :required_qualification_ids, list_of(:string)
  field :required_training_ids, list_of(:string)
  field :resource_availability_pressure_count, :integer, min: 0
  field :resource_availability_reason_counts, map_of(integer(min: 0))
  field :resource_availability_reason_ids, list_of(:string)
  field :resource_blocked_contact_ids_by_blocking_dimension, map_of(list_of(:stable_id))
  field :resource_blocked_contact_ids_by_spacecraft_id, map_of(list_of(:stable_id))
  field :resource_blocking_dimension_counts, map_of(integer(min: 0))
  field :resource_source_quality_counts, map_of(integer(min: 0))
  field :resource_trust_boundary_status_counts, map_of(integer(min: 0))
  field :review_timeline_ids, list_of(:stable_id)
  field :schema_validation_error_count, :integer, min: 0
  field :schema_validation_fail_count, :integer, min: 0
  field :schema_validation_pass_count, :integer, min: 0
  field :schema_validation_remediation_count, :integer, min: 0
  field :schema_validation_status_counts, map_of(integer(min: 0))
  field :schema_validation_warning_count, :integer, min: 0
  field :source_artifact_ids, list_of(:stable_id)
  field :source_artifact_type_counts, map_of(integer(min: 0))
  field :source_dependent_activity_ids, list_of(:stable_id)
  field :source_dependent_timeline_ids, list_of(:stable_id)

  field :source_operational_readiness_gate, :object do
    field :id,
          enum([
            "source_contract",
            "operational_mode",
            "adapter_boundary",
            "mission_policy",
            "operator_training",
            "resource_availability",
            "operator_review",
            "scheduler_handoff"
          ]),
          required: true,
          nullable: true

    field :status, enum(["passed", "review_required", "analysis_only", "blocked"]),
      required: true,
      nullable: true

    field :classification, enum(["importable", "review_only", "analysis_only", "blocked"]),
      required: true,
      nullable: true

    field :reason, :string, required: true, nullable: true

    field :analysis_mode,
          enum([
            "analysis_only",
            "simulation",
            "rehearsal",
            "trade_study",
            "training",
            "not_for_execution"
          ])

    field :analysis_mode_source, :string
    field :blocked_import_count, :integer, min: 0
    field :scheduler_handoff_status_counts, map_of(integer(min: 0))
    field :changed_field_counts, map_of(integer(min: 0))
    field :changed_timeline_ids, list_of(:stable_id)
    field :current_freshness_count, :integer, min: 0
    field :dependency_impact_row_count, :integer, min: 0
    field :dependency_impact_status_counts, map_of(integer(min: 0))
    field :dependent_activity_ids, list_of(:stable_id)
    field :dependent_timeline_ids, list_of(:stable_id)
    field :downstream_invalidation_reason_counts, map_of(integer(min: 0))
    field :downstream_invalidation_status_counts, map_of(integer(min: 0))
    field :downstream_product_ids, list_of(:stable_id)
    field :freshness_status_counts, map_of(integer(min: 0))
    field :impacted_dependency_activity_ids, list_of(:stable_id)
    field :impacted_dependency_timeline_ids, list_of(:stable_id)
    field :impacted_exclusive_with_activity_ids, list_of(:stable_id)
    field :impacted_exclusive_with_timeline_ids, list_of(:stable_id)
    field :impacted_source_activity_ids, list_of(:stable_id)
    field :impacted_source_timeline_ids, list_of(:stable_id)
    field :import_status_counts, map_of(integer(min: 0))
    field :invalid_scheduler_handoff_count, :integer, min: 0
    field :invalidated_downstream_product_ids, list_of(:stable_id)
    field :invalidated_downstream_product_ids_by_reason, map_of(list_of(:stable_id))
    field :manifest_review_required_count, :integer, min: 0
    field :missing_import_count, :integer, min: 0
    field :operator_training_requirement_count, :integer, min: 0
    field :operator_training_requirement_counts, map_of(integer(min: 0))
    field :publication_authority_counts, map_of(integer(min: 0))
    field :publication_ids, list_of(:stable_id)
    field :publication_status_counts, map_of(integer(min: 0))
    field :ready_for_import_count, :integer, min: 0
    field :replacement_dependent_activity_ids, list_of(:stable_id)
    field :replacement_dependent_timeline_ids, list_of(:stable_id)
    field :required_certification_ids, list_of(:string)
    field :required_operator_roles, list_of(:string)
    field :required_qualification_ids, list_of(:string)
    field :required_training_ids, list_of(:string)
    field :resource_availability_pressure_count, :integer, min: 0
    field :resource_availability_reason_counts, map_of(integer(min: 0))
    field :resource_availability_reason_ids, list_of(:string)
    field :resource_blocked_contact_ids_by_blocking_dimension, map_of(list_of(:stable_id))
    field :resource_blocked_contact_ids_by_spacecraft_id, map_of(list_of(:stable_id))
    field :resource_blocking_dimension_counts, map_of(integer(min: 0))
    field :resource_source_quality_counts, map_of(integer(min: 0))
    field :resource_trust_boundary_status_counts, map_of(integer(min: 0))
    field :review_timeline_ids, list_of(:stable_id)
    field :schema_validation_error_count, :integer, min: 0
    field :schema_validation_fail_count, :integer, min: 0
    field :schema_validation_pass_count, :integer, min: 0
    field :schema_validation_remediation_count, :integer, min: 0
    field :schema_validation_status_counts, map_of(integer(min: 0))
    field :schema_validation_warning_count, :integer, min: 0
    field :source_artifact_ids, list_of(:stable_id)
    field :source_artifact_type_counts, map_of(integer(min: 0))
    field :source_dependent_activity_ids, list_of(:stable_id)
    field :source_dependent_timeline_ids, list_of(:stable_id)
    field :stale_freshness_count, :integer, min: 0
    field :station_availability_reason_counts, map_of(integer(min: 0))
    field :station_availability_reason_ids, list_of(:string)
    field :supersedes_artifact_ids, list_of(:stable_id)
    field :timeline_diff_changed_count, :integer, min: 0
    field :timeline_diff_review_required_count, :integer, min: 0
    field :timeline_diff_row_count, :integer, min: 0
    field :timeline_ids_by_changed_field, map_of(list_of(:stable_id))
    field :timeline_publication_source_artifact_type_counts, map_of(integer(min: 0))
    field :unavailable_resource_reason_ids, list_of(:string)
    field :unknown_freshness_count, :integer, min: 0
  end

  field :stale_freshness_count, :integer, min: 0
  field :station_availability_reason_counts, map_of(integer(min: 0))
  field :station_availability_reason_ids, list_of(:string)
  field :supersedes_artifact_ids, list_of(:stable_id)
  field :timeline_diff_changed_count, :integer, min: 0
  field :timeline_diff_review_required_count, :integer, min: 0
  field :timeline_diff_row_count, :integer, min: 0
  field :timeline_ids_by_changed_field, map_of(list_of(:stable_id))
  field :timeline_publication_source_artifact_type_counts, map_of(integer(min: 0))
  field :unavailable_resource_reason_ids, list_of(:string)
  field :unknown_freshness_count, :integer, min: 0
end
