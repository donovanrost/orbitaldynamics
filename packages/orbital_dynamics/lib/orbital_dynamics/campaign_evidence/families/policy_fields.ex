defmodule OrbitalDynamics.CampaignEvidence.Families.PolicyFields do
  @moduledoc """
  The approval-policy fields every review row carries, as `Orbital.Lineage.Rows` expressions
  over the bound values `:requirement` (the row's first approval requirement), `:rule_match`
  (its preferred approval rule match), `:policy_decision` and `:policy_escalation`.
  """

  @doc "Computed fields (`{target, expression}`) to add to a row spec."
  def computed do
    first = fn key, names -> {key, {:first, Enum.map(names, &{:from, &1, key})}} end

    [
      {"requirement_type", {:from, :requirement, "requirement_type"}},
      first.("required_authority", [:requirement, :rule_match, :policy_escalation]),
      first.("policy_bundle_id", [:requirement, :policy_decision]),
      first.("rule_id", [:requirement, :rule_match, :policy_escalation]),
      first.("escalation_level", [:rule_match, :policy_escalation]),
      first.("escalation_queue", [:rule_match, :policy_escalation]),
      first.("escalation_role", [:rule_match, :policy_escalation]),
      first.("sla_s", [:rule_match, :policy_escalation]),
      {"source_policy_decision", "policy_decision"},
      {"source_policy_escalation", {:non_empty, {:bound, :policy_escalation}}}
    ]
  end

  @doc "Fields copied as they are."
  def passthrough, do: ["approval_requirements", "approval_rule_matches"]
end
