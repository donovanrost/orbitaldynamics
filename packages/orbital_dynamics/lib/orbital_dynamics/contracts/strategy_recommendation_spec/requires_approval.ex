defmodule OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.RequiresApproval do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id, required: true
  field :activity_type, :string, required: true
  field :action, :string, required: true
  field :reason, :string, required: true

  field :activity_context,
        nested(OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.ActivityContext)

  field :approval_rule_matches,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.ApprovalRuleMatches)
        )

  field :policy_bundle_id, :stable_id

  field :policy_classification,
        enum({Orbital.Governance.Policy, :capabilities, [], :classifications})

  field :policy_decision, :object do
    field :classification, enum({Orbital.Governance.Policy, :capabilities, [], :classifications})

    field :escalations, list_of(:object) do
      field :classification,
            enum({Orbital.Governance.Policy, :capabilities, [], :classifications})

      field :escalation_level, :string
      field :escalation_queue, :string
      field :escalation_role, :string
      field :required_authority, :string
      field :rule_id, :stable_id
      field :sla_s, :number
    end

    field :policy_bundle_id, :stable_id
  end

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
