defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.PolicyDecision2 do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    description: "Stable executable contract identifier",
    const: "policy_decision.v2"

  field :classification,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"]), required: true

  field :approval_requirement_count, :integer, min: 0
  field :assumptions, :map, schema: %{"additionalProperties" => true}

  field :authority_context,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.AuthorityContext)

  field :authority_context_evaluation,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.AuthorityContextEvaluation)

  field :eligibility_status, :string

  field :escalations,
        list_of(nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.Escalations))

  field :fallback_policy, :map

  field :model_limits,
        list_of(
          enum([
            "artifact_classification_only",
            "no_command_execution",
            "no_schedule_mutation",
            "no_external_authority_lookup",
            "no_multi_step_workflow_execution"
          ])
        )

  field :policy_bundle_id, :stable_id
  field :risk_count, :integer, min: 0

  field :rule_matches,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ApprovalRuleMatches)
        )
end
