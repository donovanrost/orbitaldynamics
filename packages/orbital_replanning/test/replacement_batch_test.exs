defmodule Orbital.Replanning.ReplacementBatchTest do
  use ExUnit.Case, async: false
  import Orbital.Campaign.Planner.TestSupport
  alias Orbital.Replanning.{RepairNative, RepairReplacementSelection}

  defp select(offers, policy, occupied \\ [], overrides \\ %{}) do
    source = downlink("source", 0, 1)
    acc = %{activities: occupied, used_replacement_ids: MapSet.new()}

    context = %{
      candidates: offers,
      planned_activities: [source],
      current_epoch_s: 2,
      remaining_horizon: %{"starts_at_s" => 2, "ends_at_s" => 100},
      selected_activity_ids: MapSet.new(),
      degraded_modes: %{},
      repair_policy: %{command_health_activity_types: nil},
      scoring_policy: policy,
      link_capacity_policy: %{},
      source_resource_summaries: []
    }

    RepairReplacementSelection.downlink_candidate(source, acc, Map.merge(context, overrides))
  end

  test "group identity, selected equality and raw overlap keep ground semantics" do
    offers = for id <- [1, 1.0], do: downlink(id, 10, 11)
    rows = select(offers, %{}).ranking["rows"]
    assert Enum.map(rows, & &1["candidate_id"]) === [1, 1.0]
    assert Enum.all?(rows, & &1["selected"])
    assert nil == select(offers, %{}, [%{"starts_at_s" => 1}])

    assert nil ==
             select([downlink("a", 10, 11)], %{}, [], %{
               rejected_replacement_candidate_ids: MapSet.new(["a"])
             })

    assert_raise KeyError, fn -> select([%{}], %{}) end
  end

  test "a wide product fails before another candidate's throughput sum" do
    huge = fn id, t ->
      Map.put(refreshed_downlink(id, t, t + 1), "estimated_throughput_mb", 1.0e308)
    end

    offers = [refreshed_downlink("a", 10, 11), huge.("z", 10)]

    for {policy, operation} <- [{%{"schedule_move_cost_weight" => 1.0e308}, :*}, {%{}, :+}] do
      try do
        select(offers, policy, [huge.("held", 1)])
        flunk("expected arithmetic failure")
      rescue
        ArithmeticError -> assert [{:erlang, ^operation, _, _} | _] = __STACKTRACE__
      end
    end
  end

  test "zero signs, missing evidence and the three pressure flags" do
    policy = %{
      "schedule_churn_cost_weight" => 0.0,
      "schedule_move_cost_weight" => 0.0,
      "risk_weight" => -2
    }

    pressures = %{
      station_pressure_sources_by_candidate_id: %{"a" => ["calendar", "allocation"]},
      contact_intent_pressure_by_candidate_id: %{"a" => ["stale"]},
      contact_contention_resolution_group_ids_by_candidate_id: %{"a" => ["g"]}
    }

    [row] = select([downlink("a", 10, 11)], policy, [], pressures).ranking["rows"]
    assert row["schedule_churn_penalty"] === -0.0
    assert row["schedule_move_penalty"] === -0.0
    assert row["station_calendar_pressure_penalty"] === 2
    assert row["contact_intent_pressure_penalty"] === 2
    assert row["contact_contention_resolution_pressure_penalty"] === 2
    assert row["link_capacity_pressure_penalty"] === 0.0
    assert row["resource_projection_pressure_penalty"] === 0.0
    assert row["ranking_score"] === 16.0
    refute Map.has_key?(row, "link_capacity_pressure_shortfall_mb")
    refute Map.has_key?(row, "resource_projection_pressure_risk_indicators")
  end

  test "the binding rejects malformed offers and enforces both scheduler limits" do
    offer = {"a", false, 10, 10, {true, false, false}, {5, 3}, 0}
    batch = fn rows -> {0, {0, 0, 1}, rows} end

    assert [{0, {10, 0, 0, {-1, +0.0, +0.0, -1, +0.0}, 8.0}, 2}] =
             RepairNative.rank_small(batch.([offer]))

    assert RepairNative.rank_small(batch.([offer])) === RepairNative.rank_large(batch.([offer]))

    for bad <- [
          put_elem(offer, 6, -1),
          put_elem(offer, 5, {1, nil}),
          put_elem(offer, 1, 1),
          put_elem(offer, 0, :a)
        ] do
      assert_raise ArgumentError, fn -> RepairNative.rank_large(batch.([bad])) end
    end

    for rows <- [List.duplicate(offer, 129), [put_elem(offer, 0, String.duplicate("a", 16_385))]] do
      assert_raise ArgumentError, fn -> RepairNative.rank_small(batch.(rows)) end
      assert length(RepairNative.rank_large(batch.(rows))) == length(rows)
    end
  end

  test "one batch per ordinary choice, checked overflow replay, and exceptional bypass" do
    Code.ensure_loaded!(RepairNative)
    session = :trace.session_create(:replacement_batch, self(), [])
    on_exit(fn -> :trace.session_destroy(session) end)
    normal = downlink("a", 10, 11)

    for {offers, policy, expected} <- [
          {[], %{}, [0, 0]},
          {[normal, downlink("b", 12, 13)], %{}, [1, 0]},
          {[downlink(1, 10, 11)], %{}, [0, 0]},
          {[normal], %{"schedule_churn_cost_weight" => 2 ** 70}, [0, 0]},
          {[normal], %{"schedule_move_cost_weight" => 2 ** 62}, [1, 0]},
          {Enum.map(1..129, &downlink(to_string(&1), 10, 11)), %{}, [0, 1]}
        ] do
      mfas = [{RepairNative, :rank_small, 1}, {RepairNative, :rank_large, 1}]
      for mfa <- mfas, do: assert(1 == :trace.function(session, mfa, true, [:call_count]))
      result = select(offers, policy)

      counts =
        for mfa <- mfas do
          {:call_count, n} = :trace.info(session, mfa, :call_count)
          :trace.function(session, mfa, false, [:call_count])
          n
        end

      assert counts == expected

      if policy["schedule_move_cost_weight"] do
        assert hd(result.ranking["rows"])["schedule_move_penalty"] === -(10 * 2 ** 62)
      end
    end
  end
end
