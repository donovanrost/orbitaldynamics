defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ApprovalRequirements do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id, required: true
  field :activity_type, :string, required: true
  field :action, :string, required: true
  field :reason, :string, required: true

  field :activity_context,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ActivityContext)

  field :approval_rule_matches,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ApprovalRuleMatches)
        )

  field :policy_bundle_id, :stable_id

  field :policy_classification,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])

  field :policy_decision,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.PolicyDecision)

  field :required_authority, :string

  field :requirement_type,
        enum([
          "contact_schedule_change",
          "observation_reassignment",
          "maneuver_timing_change",
          "downstream_window_review",
          "strategic_addition",
          "cancellation",
          "command_review",
          "health_check_review",
          "operator_review"
        ])

  field :rule_id, :stable_id
  field :schema_contract, :string, const: "approval_requirement.v2"
end
