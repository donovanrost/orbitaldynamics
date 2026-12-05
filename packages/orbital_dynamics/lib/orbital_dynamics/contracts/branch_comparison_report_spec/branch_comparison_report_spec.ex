defmodule OrbitalDynamics.CampaignPlanner.BranchComparisonReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "branch_comparison_report.v1",
    family: "branch_comparison_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "deterministic_strategy_branch_score_comparison"
  field :source, :string, required: true, const: "campaign_strategy.branches"
  field :branch_count, :integer, required: true, min: 0
  field :recommended_branch_id, :stable_id, required: true, nullable: true

  field :rows, list_of(nested(OrbitalDynamics.CampaignPlanner.BranchComparisonReportSpec.Rows)),
    required: true

  field :assumptions, :map, required: true

  field :model_limits,
        list_of(enum({OrbitalDynamics.CampaignPlanner, :branch_comparison_model_limits, []})),
        const: {:source, {OrbitalDynamics.CampaignPlanner, :branch_comparison_model_limits, []}},
        const_message: "must match branch comparison model limits"

  field :recommendation_eligibility_mode, :string, const: "hard"
  field :recommendation_status, enum(["recommendable", "no_recommendable_branch"])
  field :eligible_ranked_branch_ids, list_of(:stable_id)

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.CampaignPlanner.BranchComparisonReportSpec.Checks.validate_semantics(
        [],
        path,
        artifact
      )
end
