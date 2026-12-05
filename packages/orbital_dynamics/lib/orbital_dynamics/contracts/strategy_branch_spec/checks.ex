defmodule OrbitalDynamics.CampaignPlanner.StrategyBranchSpec.Checks do
  @moduledoc """
  Cross-field and embedded-artifact checks of `strategy_branch.v1`. Types, required fields,
  enums and ranges are derived by `OrbitalDynamics.CampaignPlanner.StrategyBranchSpec`; this
  module runs after them (spec `semantic_checks/2`) and from the strategy hub.
  """

  alias Orbital.Artifact.Catalog

  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]
  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  def validate(issues, path, branch) do
    issues
    |> validate_rows(
      path <> ".events",
      Map.get(branch, "events", []),
      &OrbitalDynamics.Contracts.BranchEventContracts.validate_event/3
    )
    |> embedded(
      path <> ".resource_projection_report",
      "resource_projection_report.v1",
      branch["resource_projection_report"]
    )
    |> embedded(path <> ".policy_decision", "policy_decision.v1", branch["policy_decision"])
    |> validate_summary_consistency(path, branch)
    |> validate_rows(
      path <> ".approval_requirements",
      Map.get(branch, "approval_requirements", []),
      fn acc, row_path, row ->
        Catalog.validate_embedded(acc, row_path, "approval_requirement.v1", row)
      end
    )
  end

  defp embedded(issues, _path, _name, nil), do: issues
  defp embedded(issues, _path, _name, :null), do: issues

  defp embedded(issues, path, name, %{} = value),
    do: Catalog.validate_embedded(issues, path, name, value)

  defp embedded(issues, _path, _name, _value), do: issues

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
