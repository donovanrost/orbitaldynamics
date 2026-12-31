defmodule Orbital.Replanning.StrategicScoresTest do
  use ExUnit.Case, async: false
  alias Orbital.Campaign.Planner.{StrategicScoreTerms, StrategyMetrics, TestSupport}
  alias Orbital.Campaign.Planner.StrategicScoreTerms.Native
  alias Orbital.CampaignEvidence.Families.RiskKinds

  alias Orbital.Replanning.{
    StrategyBranchEvaluation,
    StrategyRequestNormalization,
    RepairOrchestration
  }

  alias Orbital.ReplanningEvidence.StrategyPolicyNormalization

  defp prepare(activities, risks, weights, opts \\ []) do
    request = %{
      strategy_policy: StrategyPolicyNormalization.strategy(weights),
      mission_state: %{"resources" => %{"fuel_margin" => 2}},
      prior_plan: %{"activities" => []}
    }

    branch = %{"events" => [%{"type" => "fuel_preservation_mode"}], "probability" => 0.5}

    StrategicScoreTerms.prepare(branch, request, StrategicScoreTerms.classifier(), %{
      activities: activities,
      repair_terms: %{"schedule_churn_penalty" => -2, "schedule_move_penalty" => -1},
      indicators: risks,
      approvals: 2,
      resource_adjustment: 1,
      feedback_adjustment: "-3",
      objectives: Keyword.get(opts, :objectives, StrategyMetrics.objectives(activities, request)),
      priority: %{"required_target_ids" => ["t"], "ratio" => 0.5}
    })
  end

  test "production comparison keeps vetoed scores, rejection order and the empty winner" do
    plan = TestSupport.base_plan(%{})

    opts = [
      branches: [%{id: "z:increase"}, %{id: "baseline", probability: 0.5}, %{id: "a:increase"}],
      current_epoch_s: 0.0,
      mission_state: TestSupport.mission_state([])
    ]

    legacy = TestSupport.strategy(plan, opts)
    # 25 * 0.25 fuel credit plus 10 * (1 - 0.25) resource adjustment.
    assert Enum.map(legacy["branches"], &{&1["branch_id"], &1["score_terms"]["expected_score"]}) ===
             [{"a:increase", 13.75}, {"z:increase", 13.75}, {"baseline", 6.875}]

    alternatives =
      Enum.with_index(legacy["branches"], fn branch, i ->
        %{
          "id" => branch["branch_id"],
          "generation_index" => i,
          "parameters" => branch["score_terms"]
        }
      end)

    for {all, selected, eligible} <- [{false, "baseline", ["baseline"]}, {true, :null, []}] do
      config =
        Orbital.Campaign.Planner.LocalSearchSupport.hard_feasibility(
          alternatives: alternatives,
          all_infeasible?: all
        )

      result = TestSupport.strategy(plan, Keyword.put(opts, :recommendation_eligibility, config))
      report = result["recommendation_eligibility"]
      assert report["selected_branch_id"] == selected
      assert report["eligible_ranked_branch_ids"] == eligible
      assert report["counterfactual"]["branch_id"] == "a:increase"

      assert Enum.map(report["evaluations"], & &1["branch_id"]) == [
               "a:increase",
               "z:increase",
               "baseline"
             ]

      assert result["recommendation"]["recommended_branch_id"] == selected
    end
  end

  test "exceptional magnitudes stay local and ordinary latency retains the first numeric tie" do
    obs = TestSupport.observe("o", "leo_1", nil, 1, 3, 0)
    int = TestSupport.downlink("i", 5, 6)
    float = TestSupport.downlink("f", 5.0, 6.0)
    assert {:ready, _} = prepare([], [], %{coverage_weight: 1.0e51})
    assert {:ready, _} = prepare([], [], %{}, objectives: [{1, 0, 1.0e-51, 1, false}])
    assert {:native, _, _, _} = first = prepare([obs, obs, int, float], [], %{latency_weight: 1})
    second = prepare([obs, obs, float, int], [], %{latency_weight: 1})
    [{a, summary}, {b, _}] = StrategicScoreTerms.score_batch([first, second])
    assert a["latency_penalty"] === -4
    assert b["latency_penalty"] === -4.0
    assert summary["coverage"]["observed_target_count"] == 0
    assert summary["revisit"]["revisit_count"] == 1
  end

  test "ordered pressures include overlapping indicators and clamp only the residual" do
    assert Native.term_names() == StrategicScoreTerms.names()
    assert length(Enum.uniq(Native.term_names())) == 62

    overlap = %{
      "type" => "downlink_completion_gap",
      "feedback_scope" => "contact_contention",
      "derivation_reasons" => ["contact_allocation"]
    }

    other = %{"type" => "unknown"}
    risks = [overlap, other, %{"type" => "model_acceptance_pressure"}]

    assert StrategicScoreTerms.classifier().(risks) ==
             Enum.map(StrategicScoreTerms.kinds(), &RiskKinds.count(&1, risks))

    obs = TestSupport.observe("a", "leo_1", "t", 1, 3, 4)
    link = Map.put(TestSupport.downlink("d", 5, 6), "score", 1)
    activities = [obs, Map.put(obs, "id", "b"), link, %{"scenario_id" => "x", "score" => 1}]

    weights = %{
      mission_value_weight: 2,
      coverage_weight: 5,
      revisit_weight: 3,
      latency_weight: 2,
      downlink_completion_weight: 8,
      fuel_preservation_weight: 4,
      schedule_stability_weight: 1,
      asset_balance_weight: 6,
      priority_commitment_weight: 10,
      risk_weight: 3,
      approval_load_weight: 1,
      probability_weight: 2
    }

    input = fn evidence ->
      prepare(activities, evidence, weights, objectives: [{2, 1, 4.0, 3, true}])
    end

    assert {:native, row, _, _} = input.(risks)
    assert Native.large([row]) === Native.small([row])
    assert_raise ArgumentError, fn -> Native.large([put_elem(row, 4, {3, [1], 2})]) end
    assert_raise ArgumentError, fn -> Native.small([:invalid]) end

    [{terms, metrics}, {more, _}] =
      StrategicScoreTerms.score_batch([input.(risks), input.([other | risks])])

    assert metrics["coverage"]["observed_target_count"] == 1
    assert metrics["revisit"]["revisit_count"] == 1
    assert metrics["downlink_completion"]["ratio"] === 0.5
    # Ten mission units, one unique and one repeat, two delays of two
    # seconds, half the contacts, and a load spread of two.
    expected = %{
      "mission_value_score" => 20,
      "coverage_score" => 5,
      "revisit_score" => 3,
      "latency_penalty" => -8,
      "downlink_completion_score" => 4.0,
      "fuel_preservation_score" => 8,
      "schedule_stability_penalty" => -3,
      "asset_balance_score" => 2.0,
      "priority_commitment_score" => 5.0,
      "resource_score" => 1,
      "feedback_adjustment_score" => -3.0,
      "contact_allocation_pressure_penalty" => -3,
      "contact_contention_pressure_penalty" => -3,
      "model_acceptance_pressure_penalty" => -3,
      "risk_penalty" => 0,
      "approval_load_penalty" => -2,
      "raw_score" => 23.0,
      "branch_probability" => 0.5,
      "expected_score" => 23.0
    }

    assert Map.take(terms, Map.keys(expected)) === expected
    assert Enum.all?(Map.drop(terms, Map.keys(expected)), fn {_, v} -> v === 0 end)
    assert more["risk_penalty"] === -3
    assert more["expected_score"] === 20.0
  end

  test "wide values, exact identity, signed zero, and per-row checked overflow" do
    obs = TestSupport.observe("a", "leo_1", "t", 1, 3, 2)
    big = 2 ** 70
    assert {:ready, _} = weight = prepare([obs], [], %{mission_value_weight: big})

    assert {:ready, _} =
             value = prepare([Map.put(obs, "score", big)], [], %{mission_value_weight: 2})

    assert {:ready, _} = identity = prepare([Map.put(obs, "scenario_id", 1)], [], %{})
    assert {:native, row, _, _} = overflow = prepare([obs], [], %{mission_value_weight: 2 ** 62})
    assert [:overflow] = Native.small([row])
    zero = prepare([obs], [], %{risk_weight: -1.0, latency_weight: 0.0, mission_value_weight: -3})

    [{a, _}, {b, _}, _, {c, _}, {z, _}] =
      StrategicScoreTerms.score_batch([weight, value, identity, overflow, zero])

    assert a["mission_value_score"] === 2 * big
    assert b["mission_value_score"] === 2 * big
    assert c["mission_value_score"] === 2 ** 63
    assert z["mission_value_score"] === -6
    assert z["risk_penalty"] === -0.0
    assert z["latency_penalty"] === -0.0
  end

  test "exceptional arithmetic fails before another repair" do
    request =
      StrategyRequestNormalization.normalize(%{
        prior_plan: TestSupport.base_plan(%{}),
        branches: [%{id: "baseline"}, %{id: "later"}],
        current_epoch_s: 0.0,
        mission_state: %{"resources" => %{"fuel_margin" => "bad"}},
        generated_at: ~U[2026-05-14 00:00:00Z]
      })

    repair = fn r ->
      if r.metadata["branch_id"] == "later",
        do: raise("later"),
        else: RepairOrchestration.repair(r)
    end

    assert_raise ArithmeticError, fn -> StrategyBranchEvaluation.evaluate_all(request, repair) end
  end

  test "one dispatch per public request and none for wholly exceptional evidence" do
    Code.ensure_loaded!(Native)
    session = :trace.session_create(:strategy_batch, self(), [])
    on_exit(fn -> :trace.session_destroy(session) end)

    for {n, weight, counts} <- [{3, 1, [1, 0]}, {10, 1, [0, 1]}, {3, 2 ** 70, [0, 0]}] do
      mfas = [{Native, :small, 1}, {Native, :large, 1}]
      for mfa <- mfas, do: assert(1 == :trace.function(session, mfa, true, [:call_count]))
      branches = [%{id: "baseline"} | for(i <- 1..(n - 1), do: %{id: "a#{i}"})]

      artifact =
        TestSupport.strategy(TestSupport.base_plan(%{}),
          branches: branches,
          current_epoch_s: 0.0,
          strategy_policy: %{mission_value_weight: weight}
        )

      assert artifact["recommendation"]["recommended_branch_id"] == "a1"

      assert Enum.map(artifact["branches"], & &1["branch_id"]) ==
               Enum.sort(Enum.map(branches, & &1.id))

      actual =
        for mfa <- mfas do
          {:call_count, c} = :trace.info(session, mfa, :call_count)
          :trace.function(session, mfa, false, [:call_count])
          c
        end

      assert counts == actual
    end
  end
end
