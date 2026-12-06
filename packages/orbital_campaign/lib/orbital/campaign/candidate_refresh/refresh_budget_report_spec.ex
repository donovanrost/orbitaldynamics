defmodule Orbital.Campaign.CandidateRefresh.RefreshBudgetReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "refresh_budget_report.v1",
    family: "refresh_budget_report",
    version: 1,
    nested_contracts: []

  field :schema_contract, :string, required: true, const: "refresh_budget_report.v1"
  field :model, :string, required: true, const: "deterministic_candidate_limit_after_filters"
  field :input_candidate_count, :integer, required: true, min: 0
  field :kept_candidate_count, :integer, required: true, min: 0
  field :dropped_candidate_count, :integer, required: true, min: 0
  field :kept_candidate_ids, list_of(:stable_id), required: true
  field :dropped_candidate_ids, list_of(:stable_id), required: true
  field :max_candidate_activities, :integer, required: true, min: 0
  field :selection_order, :string, required: true
  field :assumptions, :map, required: true

  field :model_limits,
        list_of(enum({Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []})),
        const: {:source, {Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []}},
        const_message: "must match candidate refresh model limits"

  field :invalid_candidate_limit_policy, :boolean

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      Orbital.Campaign.CandidateRefresh.RefreshBudgetReportSpec.Checks.validate_semantics(
        [],
        path,
        artifact
      )
end
