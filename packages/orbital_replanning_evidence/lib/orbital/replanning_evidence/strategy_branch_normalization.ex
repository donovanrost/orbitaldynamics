defmodule Orbital.ReplanningEvidence.StrategyBranchNormalization do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    ReplanningEvidence.BranchEventNormalizer,
    ReplanningEvidence.CandidateRefreshNormalization,
    CampaignEvidence.ScalarValues,
    ReplanningEvidence.StrategyBranchEventAliases,
    CampaignEvidence.WhatIfScenario
  }

  def normalize_branches(nil), do: []

  def normalize_branches(branches) when is_list(branches) do
    branches
    |> Enum.map(&normalize_branch(&1))
    |> Enum.sort_by(& &1["id"])
  end

  def normalize_branch(%WhatIfScenario{} = branch) do
    branch
    |> Map.from_struct()
    |> normalize_branch()
  end

  def normalize_branch(branch) do
    branch = Encoding.stringify_keys(branch || %{})
    branch_id = Encoding.encode_value(Map.fetch!(branch, "id"))

    %{
      "id" => branch_id,
      "label" => Map.get(branch, "label") || branch_id,
      "probability" => normalize_probability(Map.get(branch, "probability", 1.0), branch_id),
      "events" => normalize_events(Map.get(branch, "events", [])),
      "policy_overrides" => Map.get(branch, "policy_overrides", %{}),
      "realized_state_overrides" => Map.get(branch, "realized_state_overrides", %{}),
      "candidate_refresh" =>
        CandidateRefreshNormalization.artifact(
          Map.get(branch, "candidate_refresh") || Map.get(branch, "refreshed_candidates")
        ),
      "candidate_refresh_request" =>
        CandidateRefreshNormalization.request(
          Map.get(branch, "candidate_refresh_request") || Map.get(branch, "refresh_request")
        ),
      "metadata" => Map.get(branch, "metadata", %{})
    }
  end

  def normalize_events(events) do
    events
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.map(&StrategyBranchEventAliases.normalize/1)
    |> Enum.map(&BranchEventNormalizer.normalize_event/1)
    |> Enum.sort_by(
      &{Map.get(&1, "starts_at_s", 0.0), Map.get(&1, "type", ""), Map.get(&1, "id", "")}
    )
  end

  defp normalize_probability(value, branch_id) do
    probability = ScalarValues.numeric!(value, "branch #{branch_id} probability") * 1.0

    if probability >= 0.0 and probability <= 1.0 do
      probability
    else
      raise ArgumentError, "branch #{branch_id} probability must be between 0.0 and 1.0"
    end
  end
end
