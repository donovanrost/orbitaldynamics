defmodule Orbital.Replanning.RepairScoresTest do
  use ExUnit.Case, async: false
  import Orbital.Campaign.Planner.TestSupport
  alias Orbital.Replanning.{RepairScoreTerms, RepairWorker}
  alias Orbital.Replanning.RepairNative, as: Native

  @keys ~w(resource_projection link_capacity station_calendar contact_filter contact_allocation
    contact_contention_resolution contact_intent resource_filter candidate_diff refresh_freshness
    refresh_budget candidate_rejection operational_readiness quality_gate)a
  @empty Map.new(@keys, &{&1, nil})

  defp score(activities, actions, evidence \\ %{}, policy \\ %{}) do
    deltas = Enum.map(actions, &%{repair_action: &1})
    RepairScoreTerms.build(activities, deltas, Map.merge(@empty, evidence), policy)
  end

  test "a withdrawn grant moves one contact, protects another and breaks an equal offer by ID" do
    artifact = RepairWorker.report(:repair)
    assert Enum.sort(Enum.map(artifact["activities"], & &1["id"])) == ["a", "held"]

    assert artifact["repair_metadata"]["timeline_protection"][
             "preserved_locked_or_approved_activity_ids"
           ] == ["held"]

    assert artifact["score_terms"] === %{
             "activity_score" => 20.0,
             "schedule_churn_penalty" => -100.0,
             "schedule_move_penalty" => -6.0
           }

    assert artifact["score"] === -86.0
    assert {:ok, _} = Orbital.Artifact.Catalog.validate(artifact)
  end

  test "stability reverses the ranking and reaches the comparison and recommendation" do
    stable = RepairWorker.report(:strategy)
    assert stable["recommendation"]["recommended_branch_id"] == "baseline"
    assert branch(stable, "outage")["score_terms"]["schedule_stability_penalty"] === -106.0
    flexible = RepairWorker.compare(0.25)
    assert flexible["recommendation"]["recommended_branch_id"] == "outage"
    row = Enum.find(flexible["branch_comparison_report"]["rows"], &(&1["branch_id"] == "outage"))
    assert row["repair_schedule_churn_penalty"] === -100.0
    assert row["repair_schedule_move_penalty"] === -6.0

    tradeoff =
      Enum.find(
        flexible["recommendation"]["tradeoffs"],
        &(&1["dimension"] == "schedule_stability")
      )

    assert tradeoff["recommended"] === -26.5
    assert tradeoff["delta"] === -26.5
  end

  test "a preserved prior duration is neither clamped nor parsed" do
    a = Map.put(downlink("d", 100, 160), "repair", %{"schedule_churn_s" => -3})
    r = repair(%{"activities" => [a]}, current_epoch_s: 0.0)
    assert r["score_terms"]["schedule_move_penalty"] === 0.03

    assert_raise ArithmeticError, fn ->
      repair(%{"activities" => [put_in(a, ["repair", "schedule_churn_s"], "3")]},
        current_epoch_s: 0.0
      )
    end
  end

  test "no change, no feasible replacement and non-churn reviews" do
    a = downlink("d", 100, 160)
    noop = repair(%{"activities" => [a]}, current_epoch_s: 0.0)

    assert noop["score_terms"] === %{
             "activity_score" => 10.0,
             "schedule_churn_penalty" => -0.0,
             "schedule_move_penalty" => -0.0
           }

    lost =
      repair(%{"activities" => [a]},
        current_epoch_s: 165.0,
        realized_state: %{activities: [%{id: "d", status: "missed"}]}
      )

    assert [%{"repair_action" => "canceled"}] = lost["deltas"]
    assert lost["score"] === -100.0

    assert {-400.0, _} =
             score(
               [],
               ~w(moved replaced canceled suppressed preserved preserved_executed delayed review_realized_feedback review_downstream_window unknown)
             )
  end

  test "all pressure families contribute once, including stale and repeated intent evidence" do
    selected = downlink("d", 100, 160)
    intent = Map.put(selected, "scheduler_handoff_status", "missing")

    evidence = %{
      resource_projection: %{"projected_resources" => [%{"spacecraft_available" => false}]},
      link_capacity: %{"selected_downlink_shortfall_mb" => 1},
      station_calendar: %{
        "affected_contacts" => [%{"contact_id" => "d", "capacity_fraction" => 0.5}]
      },
      contact_filter: %{"suppressed_candidate_count" => 1},
      contact_allocation: %{"rows" => [%{"effective_allocation_status" => "blocked"}]},
      contact_contention_resolution: %{
        "recommendations" => [%{"group_id" => "g", "deferred_contact_ids" => ["d", "d"]}]
      },
      contact_intent: [intent, intent],
      resource_filter: %{"suppressed_candidates" => [%{}]},
      candidate_diff: %{
        "schema_contract" => "candidate_diff_report.v1",
        "new_candidates" => [%{"id" => "new"}]
      },
      refresh_freshness: %{"status" => "stale"},
      refresh_budget: %{"dropped_candidate_ids" => ["d", nil]},
      candidate_rejection: %{"rows" => [%{"rejection_status" => "rejected"}]},
      operational_readiness: %{"import_classification" => "review_only"},
      quality_gate: %{"rows" => [%{"status" => "blocked"}]}
    }

    {total, terms} = score([selected], [], evidence, %{"risk_weight" => "2"})
    keys = Enum.map(@keys, &"#{&1}_pressure_penalty")
    assert Native.pressure_keys() == keys
    assert RepairScoreTerms.pressure_keys() == keys
    assert Map.take(terms, keys) === Map.new(keys, &{&1, -2.0})
    assert total === -18.0
  end

  test "calendar rows retain multiplicity and allocation adds only distinct new selected IDs" do
    row = %{"contact_id" => "a", "capacity_fraction" => 0.5, "allocation_status" => "allocated"}
    other = Map.put(row, "contact_id", "b")

    evidence = %{
      station_calendar: %{"affected_contacts" => [row, row]},
      contact_allocation: %{"rows" => [row, other, other, Map.put(row, "contact_id", "c")]}
    }

    {_, t} = score([downlink("a", 1, 2), downlink("b", 3, 4)], [], evidence)
    assert t["station_calendar_pressure_penalty"] === -3.0
    refute Map.has_key?(t, "contact_allocation_pressure_penalty")
  end

  test "score folds schedule before calendar and a zero weight retains its key" do
    a = Map.put(downlink("d", 1, 2), "score", 1.0e20)

    e = %{
      station_calendar: %{
        "affected_contacts" => [%{"contact_id" => "d", "capacity_fraction" => 0.5}]
      }
    }

    assert {-1.0, _} = score([a], ["moved"], e, %{"schedule_churn_cost_weight" => 1.0e20})

    for {weight, expected} <- [{0.0, -0.0}, {-0.0, 0.0}, {-3, 3}] do
      {_, t} = score([a], [], e, %{"risk_weight" => weight})
      assert t["station_calendar_pressure_penalty"] === expected
    end
  end

  test "exceptional inputs keep original diagnostics and ordering" do
    bad = %{@empty | station_calendar: %{"affected_contacts" => [1]}}
    a = %{"repair" => %{"schedule_churn_s" => "1"}}

    assert_raise ArithmeticError, fn ->
      RepairScoreTerms.build([%{"score" => 1.0e308}, %{"score" => 1.0e308}], [%{}], bad, %{})
    end

    assert_raise KeyError, fn -> RepairScoreTerms.build([a], [%{}], bad, %{}) end
    assert_raise ArithmeticError, fn -> score([a], [], bad) end

    assert_raise ArithmeticError, fn ->
      score([%{"repair" => %{"schedule_churn_s" => 1.0e308}}], [], bad, %{
        "schedule_move_cost_weight" => 2
      })
    end

    assert_raise BadMapError, fn -> score([], [], bad) end
    negative = %{contact_filter: %{"suppressed_candidate_count" => -2}}
    assert_raise ArithmeticError, fn -> score([], [], negative, %{"risk_weight" => 1.0e308}) end
    {_, t} = score([], [], negative)
    refute Map.has_key?(t, "contact_filter_pressure_penalty")
  end

  test "integer overflow replays on the VM and wide counts stay exact" do
    a = %{"id" => "d", "score" => 2 ** 62, "repair" => %{"schedule_churn_s" => 1}}
    w = %{"schedule_move_cost_weight" => 2, "schedule_churn_cost_weight" => 1, "risk_weight" => 1}
    {total, t} = score([a, a], ["replaced"], %{}, w)
    assert t["activity_score"] === 2 ** 63
    assert total === 2 ** 63 - 5

    assert {wide, _} =
             score([], [], %{contact_filter: %{"suppressed_candidate_count" => 2 ** 70}}, w)

    assert wide === -(2 ** 70)
  end

  test "the binding enforces shape, action tags and the normal scheduler cap" do
    counts = List.duplicate(0, 14)
    row = {{[1], [:moved], [2], 3, 4}, counts, 1}
    assert Native.small(row) === Native.large(row)

    for input <- [
          {[1], [], [], 1, 1},
          {[], [:invalid], [], 1, 1},
          {[], List.duplicate(:moved, 257), [], 1, 1}
        ] do
      assert_raise ArgumentError, fn -> Native.small({input, counts, 1}) end
    end

    assert_raise ArgumentError, fn -> Native.large(put_elem(row, 1, [])) end
  end

  test "one dispatch per ordinary repair and no dispatch for wide inputs" do
    Code.ensure_loaded!(Native)
    session = :trace.session_create(:repair_batch, self(), [])
    on_exit(fn -> :trace.session_destroy(session) end)

    for {run, expected} <- [
          {fn -> RepairWorker.report(:repair) end, [1, 0]},
          {fn -> score(List.duplicate(%{"id" => "d"}, 257), []) end, [0, 1]},
          {fn -> score([%{"id" => "d", "score" => 2 ** 70}], []) end, [0, 0]}
        ] do
      mfas = [{Native, :small, 1}, {Native, :large, 1}]
      for mfa <- mfas, do: assert(1 == :trace.function(session, mfa, true, [:call_count]))
      run.()

      counts =
        for mfa <- mfas do
          {:call_count, count} = :trace.info(session, mfa, :call_count)
          :trace.function(session, mfa, false, [:call_count])
          count
        end

      assert counts == expected
    end
  end
end
