defmodule OrbitalDynamics.OperationalReadiness.QualityGateSchemaValidationSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "operational_quality_gate_schema_validation_summary.v1",
    family: "operational_quality_gate_schema_validation_summary",
    version: 1,
    nested_contracts: ["quality_gate_report.v1"]

  schema_contract_field()

  field :model, :string,
    required: true,
    const: "artifact_only_quality_gate_schema_validation_summary"

  field :source, enum(["quality_gate_report.v1"]), required: true
  field :source_artifact_type, :string, required: true
  field :source_artifact_id, :stable_id, required: true
  field :source_quality_gate_report_id, :stable_id, required: true
  field :source_readiness_report_id, :stable_id, required: true
  field :schema_validation_row_count, :integer, required: true, min: 0
  field :schema_validation_pass_count, :integer, required: true, min: 0
  field :schema_validation_fail_count, :integer, required: true, min: 0
  field :schema_validation_error_count, :integer, required: true, min: 0
  field :schema_validation_warning_count, :integer, required: true, min: 0
  field :schema_validation_remediation_count, :integer, required: true, min: 0
  field :schema_validation_status_counts, map_of(integer(min: 0)), required: true
  field :schema_validation_status_ids, list_of(:string), required: true
  field :schema_validation_import_blocked, :boolean, required: true
  field :quality_gate_row_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :quality_gate_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :blocked_quality_gate_row_ids, list_of(:string), required: true
  field :review_required_quality_gate_row_ids, list_of(:string), required: true
  field :failed_schema_validation_quality_gate_row_ids, list_of(:string), required: true
  field :schema_validation_gate_ids, list_of(:string), required: true
  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
             :quality_gate_schema_validation_summary_model_limits, []}
          )
        ),
        required: true,
        const:
          {:source,
           {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
            :quality_gate_schema_validation_summary_model_limits, []}},
        const_message: "must match quality gate schema-validation summary model limits"

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field and replay checks still live in
  # the hand-written validator. Primitive field checks are derived above and run first, so this
  # only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.OperationalReadinessValidation.validate_operational_quality_gate_schema_validation_summary(
        [],
        path,
        artifact
      )
end
