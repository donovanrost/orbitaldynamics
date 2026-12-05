defmodule OrbitalDynamics.OperationalReadiness.QualityGateOperatorTrainingSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "operational_quality_gate_operator_training_summary.v1",
    family: "operational_quality_gate_operator_training_summary",
    version: 1,
    nested_contracts: ["quality_gate_report.v1"]

  schema_contract_field()

  field :model, :string,
    required: true,
    const: "artifact_only_quality_gate_operator_training_summary"

  field :source, enum(["quality_gate_report.v1"]), required: true
  field :source_artifact_type, :string, required: true
  field :source_artifact_id, :stable_id, required: true
  field :source_quality_gate_report_id, :stable_id, required: true
  field :source_readiness_report_id, :stable_id, required: true
  field :operator_training_row_count, :integer, required: true, min: 0
  field :operator_training_requirement_count, :integer, required: true, min: 0
  field :operator_training_requirement_counts, map_of(integer(min: 0)), required: true
  field :operator_training_requirement_ids, list_of(:string), required: true
  field :required_operator_roles, list_of(:string), required: true
  field :required_training_ids, list_of(:string), required: true
  field :required_certification_ids, list_of(:string), required: true
  field :required_qualification_ids, list_of(:string), required: true
  field :quality_gate_row_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :quality_gate_row_ids_by_classification, map_of(list_of(:stable_id)), required: true
  field :quality_gate_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :quality_gate_ids_by_classification, map_of(list_of(:stable_id)), required: true
  field :review_required_quality_gate_row_ids, list_of(:string), required: true
  field :blocked_quality_gate_row_ids, list_of(:string), required: true
  field :review_only_quality_gate_row_ids, list_of(:string), required: true
  field :operator_training_gate_ids, list_of(:string), required: true
  field :operator_training_review_required, :boolean, required: true
  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
             :quality_gate_operator_training_summary_model_limits, []}
          )
        ),
        required: true,
        const:
          {:source,
           {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
            :quality_gate_operator_training_summary_model_limits, []}},
        const_message: "must match quality gate operator-training summary model limits"

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field and replay checks still live in
  # the hand-written validator. Primitive field checks are derived above and run first, so this
  # only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.OperationalReadinessValidation.validate_operational_quality_gate_operator_training_summary(
        [],
        path,
        artifact
      )
end
