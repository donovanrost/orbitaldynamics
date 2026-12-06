defmodule OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalPolicy do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :action_rules, list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActionRules))
  field :auto_approvable_approval_count_limit, :number
  field :auto_approvable_risk_limit, :number
  field :blocked_risk_types, list_of(:string)
  field :operator_review_risk_limit, :number
end
