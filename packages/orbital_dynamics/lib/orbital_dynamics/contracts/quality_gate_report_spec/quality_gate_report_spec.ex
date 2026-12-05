defmodule OrbitalDynamics.CampaignPlanner.QualityGateReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "quality_gate_report.v1",
    family: "quality_gate_report",
    version: 1,
    nested_contracts: ["operational_readiness_report.v1"]

  schema_contract_field()
  schema_version_field()
  field :model, :string, required: true, const: "artifact_only_operational_quality_gate_report"
  field :report_id, :stable_id, required: true
  field :source_artifact_type, :string, required: true
  field :source_artifact_id, :stable_id, required: true
  field :source_readiness_report_id, :stable_id, required: true

  field :readiness_level,
        enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :readiness_levels}),
        required: true

  field :import_classification,
        enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :import_classifications}),
        required: true

  field :status, enum({OrbitalDynamics.OperationalReadiness, :capabilities, [], :gate_statuses}),
    required: true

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

  field :gate_count, :integer, required: true, min: 0
  field :passed_gate_count, :integer, required: true, min: 0
  field :review_gate_count, :integer, required: true, min: 0
  field :analysis_gate_count, :integer, required: true, min: 0
  field :blocked_gate_count, :integer, required: true, min: 0
  field :gate_status_counts, map_of(integer(min: 0)), required: true
  field :gate_classification_counts, map_of(integer(min: 0)), required: true

  field :rows, list_of(nested(OrbitalDynamics.CampaignPlanner.QualityGateReportSpec.Rows)),
    required: true

  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
             :quality_gate_report_model_limits, []}
          )
        ),
        required: true,
        const:
          {:source,
           {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
            :quality_gate_report_model_limits, []}},
        const_message: "must match quality gate report model limits"

  field :gate_ids_by_status, map_of(list_of(:stable_id))
  field :gate_ids_by_classification, map_of(list_of(:stable_id))
  field :quality_gate_row_ids_by_status, map_of(list_of(:stable_id))
  field :quality_gate_row_ids_by_classification, map_of(list_of(:stable_id))
  field :passed_gate_ids, list_of(:stable_id)
  field :review_required_gate_ids, list_of(:stable_id)
  field :analysis_only_gate_ids, list_of(:stable_id)
  field :blocked_gate_ids, list_of(:stable_id)

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.OperationalReadinessValidation.validate_quality_gate_report(
        [],
        path,
        artifact
      )
end
