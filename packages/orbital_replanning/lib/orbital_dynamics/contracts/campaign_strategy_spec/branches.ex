defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Branches do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :branch_id, :stable_id, required: true
  field :probability, :number, required: true, min: 0.0, max: 1.0

  field :events, list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.Events)),
    required: true

  field :candidate_plan, :map, required: true, schema: %{"additionalProperties" => true}
  field :repair_result, :map, required: true, schema: %{"additionalProperties" => true}
  field :score, :number, required: true
  field :score_terms, map_of(:number), required: true
  field :warnings, list_of(:string), required: true

  field :risk_indicators,
        list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.RiskIndicators)),
        required: true

  field :approval_status,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"]), required: true

  field :approval_requirements,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.ApprovalRequirements)
        ),
        required: true

  field :policy_decision,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.PolicyDecision2),
        required: true

  field :approval_rule_matches,
        list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalRuleMatches))

  field :assumptions, nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Assumptions)
  field :derived_source, :string
  field :feasibility_summary, :map, schema: %{"additionalProperties" => true}
  field :feedback_adjustments, :map, schema: %{"additionalProperties" => true}
  field :label, :string
  field :objective_satisfaction, :map, schema: %{"additionalProperties" => true}

  field :provenance, :object do
    field :branch_id, :stable_id
    field :branch_metadata, :map, schema: %{"additionalProperties" => true}

    field :candidate_source,
          nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.CandidateSource)

    field :source_plan_id, :stable_id
  end

  field :rank, :integer
  field :resource_impacts, :map, schema: %{"additionalProperties" => true}
  field :resource_projection_report, :map, schema: %{"additionalProperties" => true}
  field :selected, :boolean

  field :tradeoffs, list_of(:object) do
    field :dimension, :string, required: true
    field :baseline, :number, required: true
    field :recommended, :number, required: true
    field :delta, :number, required: true
  end
end
