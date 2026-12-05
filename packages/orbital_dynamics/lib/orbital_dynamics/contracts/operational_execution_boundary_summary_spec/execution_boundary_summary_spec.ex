defmodule OrbitalDynamics.OperationalReadiness.ExecutionBoundarySummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "operational_execution_boundary_summary.v1",
    family: "operational_execution_boundary_summary",
    version: 1,
    nested_contracts: ["operational_readiness_report.v1"]

  schema_contract_field()

  field :model, :string,
    required: true,
    const: "artifact_only_operational_execution_boundary_summary"

  field :source, enum(["operational_readiness_report.v1"]), required: true
  field :source_artifact_type, :string, required: true
  field :source_artifact_id, :stable_id, required: true

  field :readiness_level,
        enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :readiness_levels}),
        required: true

  field :import_classification,
        enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :import_classifications}),
        required: true

  field :status, enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :gate_statuses}),
    required: true

  field :import_eligible, :boolean, required: true
  field :handoff_only, :boolean, required: true
  field :execution_allowed, :boolean, required: true
  field :cadence_write_allowed, :boolean, required: true
  field :operator_authority_granted, :boolean, required: true

  field :execution_boundary,
        enum([
          "adapter_handoff_only",
          "operator_review_required_before_import",
          "analysis_only_not_for_execution",
          "blocked_not_for_import_or_execution"
        ]),
        required: true

  field :operational_mode_gate, :object, required: true do
    field :id, enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :gates}),
      required: true

    field :status,
          enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :gate_statuses}),
          required: true

    field :classification,
          enum(
            {OrbitalDynamics.OperationalReadiness, :capabilities, [], :import_classifications}
          ),
          required: true

    field :reason, :string, required: true

    field :analysis_mode,
          enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :analysis_modes})

    field :analysis_mode_source, :string
    field :blocked_import_count, :integer, min: 0
    field :cadence_import_status_counts, map_of(integer(min: 0))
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
    field :invalid_cadence_import_count, :integer, min: 0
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

  field :gate_count, :integer, required: true, min: 0
  field :passed_gate_count, :integer, required: true, min: 0
  field :review_gate_count, :integer, required: true, min: 0
  field :analysis_gate_count, :integer, required: true, min: 0
  field :blocked_gate_count, :integer, required: true, min: 0
  field :non_passed_gate_count, :integer, required: true, min: 0
  field :non_passed_gate_ids, list_of(:string), required: true
  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :analysis_mode,
        enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :analysis_modes})

  field :analysis_mode_source, :string

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
             :operational_execution_boundary_summary_model_limits, []}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
            :operational_execution_boundary_summary_model_limits, []}},
        const_message: "must match operational execution boundary summary model limits"

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field and replay checks still live in
  # the hand-written validator. Primitive field checks are derived above and run first, so this
  # only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.OperationalReadinessValidation.validate_operational_execution_boundary_summary(
        [],
        path,
        artifact
      )
end
