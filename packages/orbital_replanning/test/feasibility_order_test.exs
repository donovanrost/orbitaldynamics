defmodule Orbital.Replanning.FeasibilityOrderTest do
  use ExUnit.Case, async: true
  alias Orbital.Campaign.Planner.LocalSearchSupport
  alias Orbital.Replanning.StrategyRecommendationEligibility

  test "branch normalization precedes the next candidate's field checks" do
    [first, second | rest] =
      for a <- LocalSearchSupport.alternatives() do
        %{id: a["id"], score_terms: a["parameters"], score: 1, policy_decision: %{}}
      end

    config = LocalSearchSupport.hard_feasibility()
    report = StrategyRecommendationEligibility.evaluate([first, second | rest], config)

    assert Base.encode16(:crypto.hash(:sha256, :erlang.term_to_binary(report, [:deterministic]))) ==
             "A95653A4CAC98737D3A9B17F70AC3B133EBDA450CE884EE59B707FC8B5BAC62D"

    bad = LocalSearchSupport.update_candidate(config, second.id, &Map.put(&1, "unknown", true))

    assert_raise ArgumentError, ~r/strategy recommendation eligibility evaluation/, fn ->
      StrategyRecommendationEligibility.evaluate([%{first | score: self()}, second | rest], bad)
    end
  end
end
