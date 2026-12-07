defmodule Orbital.Governance.Validation.PolicyDecisionFixtures do
  alias Orbital.Evidence

  def approval_requirement_fixture_observations do
    "approval_requirement.v2"
    |> Evidence.artifact_observations(approval_requirement_fixture())
  end

  def approval_requirement_fixture do
    read_json!("study_results/approval_requirement_v2.json")
  end

  def policy_decision_fixture_observations do
    "policy_decision.v2"
    |> Evidence.artifact_observations(policy_decision_fixture())
  end

  def policy_decision_fixture do
    read_json!("study_results/policy_decision_v2.json")
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
