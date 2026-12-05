defmodule OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "candidate_rejection_report.v1",
    family: "candidate_rejection_report",
    version: 1,
    nested_contracts: ["planned_activity.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_candidate_rejection_explanation"
  field :source, :string, required: true
  field :candidate_count, :integer, required: true, min: 0
  field :row_count, :integer, required: true, min: 0
  field :rejected_count, :integer, required: true, min: 0
  field :not_rejected_count, :integer, required: true, min: 0
  field :reviewable_count, :integer, required: true, min: 0

  field :rejection_reason_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :candidate_rejection_reasons}

  field :rows,
        list_of(nested(OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec.Rows)),
        required: true

  field :assumptions, :map, required: true

  field :model_limits,
        list_of(
          enum([
            "artifact_only",
            "does_not_select_candidates",
            "does_not_mutate_schedules",
            "derived_reasons_use_declared_candidate_fields"
          ])
        ),
        const: [
          "artifact_only",
          "does_not_select_candidates",
          "does_not_mutate_schedules",
          "derived_reasons_use_declared_candidate_fields"
        ],
        const_message: "must match candidate rejection report model limits"

  field :invalid_candidate_input_count, :integer, min: 0
  field :rejected_candidate_ids, list_of(:stable_id)
  field :not_rejected_candidate_ids, list_of(:stable_id)
  field :reviewable_candidate_ids, list_of(:stable_id)
  field :invalid_candidate_input_ids, list_of(:stable_id)

  field :candidate_id_sets_by_rejection_reason, map_of(list_of(:stable_id)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :candidate_rejection_reasons}

  field :candidate_ids_by_required_operator_action, map_of(list_of(:stable_id)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :candidate_rejection_actions}

  field :required_operator_action_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :candidate_rejection_actions}

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec.Checks.validate_report(
        [],
        path,
        artifact
      )
end
