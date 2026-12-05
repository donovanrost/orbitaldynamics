defmodule OrbitalDynamics.OperationalReadiness.GateSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "operational_readiness_gate_summary.v1",
    family: "operational_readiness_gate_summary",
    version: 1,
    nested_contracts: ["operational_readiness_report.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_operational_readiness_gate_summary"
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

  field :gate_count, :integer, required: true, min: 0
  field :passed_gate_count, :integer, required: true, min: 0
  field :review_gate_count, :integer, required: true, min: 0
  field :analysis_gate_count, :integer, required: true, min: 0
  field :blocked_gate_count, :integer, required: true, min: 0
  field :non_passed_gate_count, :integer, required: true, min: 0
  field :gate_status_counts, map_of(integer(min: 0)), required: true
  field :gate_classification_counts, map_of(integer(min: 0)), required: true
  field :gate_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :gate_ids_by_classification, map_of(list_of(:stable_id)), required: true
  field :passed_gate_ids, list_of(:stable_id), required: true
  field :review_required_gate_ids, list_of(:stable_id), required: true
  field :analysis_only_gate_ids, list_of(:stable_id), required: true
  field :blocked_gate_ids, list_of(:stable_id), required: true
  field :non_passed_gate_ids, list_of(:stable_id), required: true

  field :non_passed_gates,
        list_of(nested(OrbitalDynamics.Contracts.OperationalFragments.NonPassedGates)),
        required: true

  field :gates, list_of(nested(OrbitalDynamics.Contracts.OperationalFragments.NonPassedGates)),
    required: true

  field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
             :operational_readiness_gate_summary_model_limits, []}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext,
            :operational_readiness_gate_summary_model_limits, []}},
        const_message: "must match operational readiness gate summary model limits"

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field and replay checks still live in
  # the hand-written validator. Primitive field checks are derived above and run first, so this
  # only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.OperationalReadinessValidation.validate_operational_readiness_gate_summary(
        [],
        path,
        artifact
      )
end
