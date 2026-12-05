defmodule OrbitalDynamics.Contracts.PolicyValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  def validate_approval_requirement(issues, path, requirement),
    do:
      validate_approval_requirement(
        issues,
        path,
        requirement,
        policy_model_limits(),
        OrbitalDynamics.Contracts.PolicyFieldGroups.rule_match()
      )

  def validate_approval_requirement(
        issues,
        path,
        requirement,
        model_limits,
        rule_match_field_groups
      ) do
    OrbitalDynamics.Policy.ApprovalRequirementSpec.Checks.validate(
      issues,
      path,
      requirement,
      model_limits,
      rule_match_field_groups
    )
  end

  def validate_optional_decision_evidence(issues, path, decision, model_limits) do
    OrbitalDynamics.Policy.ApprovalRequirementSpec.Checks.validate_policy_decision_evidence(
      issues,
      path,
      decision,
      model_limits
    )
  end

  def validate_optional_decision_evidence(issues, path, decision),
    do: validate_optional_decision_evidence(issues, path, decision, policy_model_limits())

  def validate_optional_escalation(issues, path, row, field) do
    case Map.get(row, field) do
      nil ->
        issues

      %{} = escalation ->
        OrbitalDynamics.Contracts.PolicyEscalationContracts.validate(
          issues,
          "#{path}.#{field}",
          escalation
        )

      _value ->
        [error("#{path}.#{field}", "must be an object") | issues]
    end
  end

  def validate_decision(issues, path, decision, model_limits, rule_match_field_groups) do
    OrbitalDynamics.Policy.PolicyDecisionSpec.Checks.validate(
      issues,
      path,
      decision,
      model_limits,
      rule_match_field_groups
    )
  end

  def validate_decision(issues, path, decision),
    do:
      validate_decision(
        issues,
        path,
        decision,
        policy_model_limits(),
        OrbitalDynamics.Contracts.PolicyFieldGroups.rule_match()
      )

  def validate_rule_match(issues, path, match, rule_match_field_groups) do
    OrbitalDynamics.Contracts.PolicyRuleMatchContracts.validate(
      issues,
      path,
      match,
      rule_match_field_groups
    )
  end

  def validate_rule_match(issues, path, match),
    do:
      validate_rule_match(
        issues,
        path,
        match,
        OrbitalDynamics.Contracts.PolicyFieldGroups.rule_match()
      )

  defp policy_model_limits,
    do: OrbitalDynamics.Policy.model_limits()
end
