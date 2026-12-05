defmodule OrbitalDynamics.CampaignPlanner.StrategyBranchSpec.ApprovalRequirements do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id, required: true
  field :activity_type, :string, required: true
  field :action, :string, required: true
  field :reason, :string, required: true

  field :activity_context,
        nested(OrbitalDynamics.CampaignPlanner.StrategyBranchSpec.ActivityContext)

  field :approval_rule_matches,
        list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalRuleMatches))

  field :policy_bundle_id, :stable_id

  field :policy_classification,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])

  field :policy_decision, :object do
    field :classification,
          enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])

    field :escalations, list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.Escalations))
    field :policy_bundle_id, :stable_id
  end

  field :required_authority, :string

  field :requirement_type, :string,
    schema: %{
      "enum" => [
        "contact_schedule_change",
        "observation_reassignment",
        "maneuver_timing_change",
        "downstream_window_review",
        "strategic_addition",
        "cancellation",
        "command_review",
        "health_check_review",
        "operator_review"
      ]
    }

  field :rule_id, :stable_id
  field :schema_contract, :string, const: "approval_requirement.v1"
end
