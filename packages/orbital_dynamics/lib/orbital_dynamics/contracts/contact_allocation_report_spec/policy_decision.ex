defmodule OrbitalDynamics.Contracts.ContactAllocationReportSpec.PolicyDecision do
  @moduledoc false

  use OrbitalDynamics.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    description: "Stable executable contract identifier",
    const: "policy_decision.v1"

  field :classification,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"]), required: true

  field :approval_requirement_count, :integer, min: 0
  field :assumptions, :map, schema: %{"additionalProperties" => true}

  field :authority_context,
        nested(OrbitalDynamics.Contracts.ContactAllocationReportSpec.AuthorityContext)

  field :authority_context_evaluation,
        nested(OrbitalDynamics.Contracts.ContactAllocationReportSpec.AuthorityContextEvaluation)

  field :eligibility_status, :string

  field :escalations,
        list_of(nested(OrbitalDynamics.Contracts.ContactAllocationReportSpec.Escalations))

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
        list_of(nested(OrbitalDynamics.Contracts.ContactAllocationReportSpec.ApprovalRuleMatches))
end
