defmodule OrbitalDynamics.CampaignPlanner.StrategyBranchSpec.Checks do
  @moduledoc """
  Cross-field and embedded-artifact checks of `strategy_branch.v2`. Types, required fields,
  enums and ranges are derived by `OrbitalDynamics.CampaignPlanner.StrategyBranchSpec`; this
  module runs after them (spec `semantic_checks/2`) and from the strategy hub.
  """

  alias Orbital.Governance.Contracts.PolicyValidation

  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]
  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  # Same order and semantics as the retired `StrategyBranchContracts.validate/7`: the embedded
  # artifacts are checked by the semantic validators of their families (not by the full catalogue
  # contract, whose enums are stricter than the branch fragment's).
  def validate(issues, path, branch) do
    issues
    |> validate_rows(
      path <> ".events",
      Map.get(branch, "events", []),
      &Orbital.Activity.Contracts.BranchEventContracts.validate_event/3
    )
    |> validate_optional_resource_projection_report(
      path <> ".resource_projection_report",
      Map.get(branch, "resource_projection_report")
    )
    |> PolicyValidation.validate_decision(
      path <> ".policy_decision",
      Map.get(branch, "policy_decision", %{})
    )
    |> validate_summary_consistency(path, branch)
    |> validate_rows(
      path <> ".approval_requirements",
      Map.get(branch, "approval_requirements", []),
      &PolicyValidation.validate_approval_requirement/3
    )
  end

  defp validate_optional_resource_projection_report(issues, _path, nil), do: issues

  defp validate_optional_resource_projection_report(issues, path, %{} = report),
    do:
      Orbital.Artifact.Catalog.validate_embedded(
        issues,
        path,
        "resource_projection_report.v2",
        report
      )

  defp validate_optional_resource_projection_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  defp validate_summary_consistency(issues, path, branch) do
    policy_decision =
      case Map.get(branch, "policy_decision") do
        %{} = decision -> decision
        _decision -> %{}
      end

    approval_requirements = Map.get(branch, "approval_requirements", [])
    risk_indicators = Map.get(branch, "risk_indicators", [])

    issues =
      issues
      |> validate_expected_score(path, branch)
      |> expect_field_equals(
        path <> ".policy_decision",
        policy_decision,
        "classification",
        Map.get(branch, "approval_status"),
        "must match branch approval_status"
      )

    if policy_decision_has_rule_matches?(policy_decision) do
      issues
    else
      issues
      |> expect_field_equals(
        path <> ".policy_decision",
        policy_decision,
        "approval_requirement_count",
        if(is_list(approval_requirements), do: length(approval_requirements)),
        "must match branch approval_requirements count"
      )
      |> expect_field_equals(
        path <> ".policy_decision",
        policy_decision,
        "risk_count",
        if(is_list(risk_indicators), do: length(risk_indicators)),
        "must match branch risk_indicators count"
      )
    end
  end

  defp policy_decision_has_rule_matches?(%{"rule_matches" => rule_matches})
       when is_list(rule_matches) and rule_matches != [],
       do: true

  defp policy_decision_has_rule_matches?(_policy_decision), do: false

  defp validate_expected_score(
         issues,
         path,
         %{"score" => score, "score_terms" => %{"expected_score" => expected_score}}
       )
       when is_number(score) and is_number(expected_score) do
    if abs(score - expected_score) <= 1.0e-9 do
      issues
    else
      [error(path <> ".score", "must match score_terms.expected_score") | issues]
    end
  end

  defp validate_expected_score(issues, _path, _branch), do: issues
end
