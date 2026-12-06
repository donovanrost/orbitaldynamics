defmodule OrbitalDynamics.CampaignEvidence.Families.PolicyFields do
  @moduledoc """
  The approval-policy fields every review row carries, as `Orbital.Lineage.Rows` expressions
  over the bound values `:requirement` (the row's first approval requirement), `:rule_match`
  (its preferred approval rule match), `:policy_decision` and `:policy_escalation`.
  """

  alias OrbitalDynamics.HandoffManifest.{ApprovalContextPolicy, JsonNormalization}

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

  @doc """
  The approval policy values of a manifest row's source review row (the `bind` of handoff row
  specs): the first requirement and rule match, the source policy decision and the escalation
  that matches them.
  """
  def handoff_bound(row) do
    policy_decision = JsonNormalization.stringify_keys(row["source_policy_decision"] || %{})

    %{
      requirement: ApprovalContextPolicy.first_requirement(row),
      rule_match: ApprovalContextPolicy.first_rule_match(row),
      policy_decision: policy_decision,
      policy_escalation:
        (row["source_policy_escalation"] ||
           ApprovalContextPolicy.preferred_escalation(policy_decision["escalations"], row, %{}))
        |> JsonNormalization.stringify_keys()
    }
  end
end
