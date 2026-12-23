defmodule Orbital.MissionAnalysis.CaptureTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Scheduling.{Contacts, ContactLedger}

  def contact_rate(rate), do: rate

  defp plan(initial, priority, window, opts \\ []) do
    demand = %{
      "members" => ["tx"],
      "assets" => ["sat"],
      "priority" => 2,
      "min_session_s" => 1,
      "max_session_s" => 100,
      "min_gap_s" => 0,
      "starts_at_s" => 0,
      "ends_at_s" => 100,
      "kind" => "delivery",
      "deliver_within_s" => Keyword.get(opts, :delay, 5)
    }

    capture = %{
      "priorities" => %{"image" => priority},
      "site_change_s" => 0,
      "capture_guard_s" => 3
    }

    plan = %{
      "captures" => capture,
      "assets" => %{"sat" => %{"handover_s" => 0}},
      "terminals" => %{"station" => %{"antennas" => 1, "setup_s" => 0, "teardown_s" => 0}},
      "demands" => %{"d" => Map.merge(demand, Keyword.get(opts, :target, %{}))},
      "sample_step_s" => 5,
      "retry_step_s" => 1,
      "max_retries" => 1
    }

    policy = %{
      plan: plan,
      start: 0,
      stop: 100,
      sample: fn _, _ -> %{"margin_db" => 1} end,
      inventory: %{
        "sat" => %{
          initial: initial,
          frame: 25,
          delay: demand["deliver_within_s"],
          demands: ["d"]
        }
      }
    }

    requests = %{
      "tx" => %{
        id: "tx",
        model: __MODULE__,
        subject: %{id: "station"},
        parameters: %{"from_storage" => true}
      },
      "image" => %{
        id: "image",
        resource_costs: %{},
        value: 1,
        duration_s: 4,
        subject: %{id: "target"},
        parameters: %{}
      }
    }

    rows =
      for {id, start, stop} <- [{"tx", window, 100}, {"image", 20.0, 24.0}] do
        %{
          "id" => id,
          "request_id" => id,
          "asset_id" => "sat",
          "starts_at_s" => start,
          "ends_at_s" => stop
        }
      end

    alternatives =
      for t <- Keyword.get(opts, :alternatives, []) do
        %{
          "id" => "retry-#{t}",
          "request_id" => "image",
          "asset_id" => "sat",
          "starts_at_s" => t,
          "ends_at_s" => t + 4
        }
      end

    trial = fn row, {:ok, a, d, b, c} ->
      act = Map.put(row, "id", row[:session_id] || row["id"])

      if row["id"] in Keyword.get(opts, :refuse, []) do
        {:cont,
         {:ok, a, [%{"reason" => "physical_refusal", "opportunity_id" => row["id"]} | d], b, c}}
      else
        {:cont,
         {:ok, [act | a], [%{"reason" => "selected", "opportunity_id" => row["id"]} | d], b, c}}
      end
    end

    {:ok, _, decisions, _, cache} =
      Contacts.run(
        rows ++ alternatives,
        requests,
        %{{"sat", "tx"} => 4},
        policy,
        0,
        {:ok, [], [], %{"sat" => %{}}, %{}},
        trial
      )

    for row <- [List.last(rows) | alternatives] do
      assert Enum.count(decisions, &(&1["opportunity_id"] == row["id"])) == 1
    end

    ContactLedger.build(policy, cache.site_search, Map.values(requests))
  end

  test "an empty queue wakes on commit, prorates a deadline and retains the sub-clock tail" do
    l = plan(0, 1, 20)
    assert [%{"starts_at_s" => 24, "ends_at_s" => 30}] = l["sessions"]
    assert %{"delivered_bit" => 24, "remaining_bit" => 1} = l["demands"]["d"]
    assert l["demands"]["d"]["late_bit"] == 5
    assert l["inventory"]["sat"]["by_priority"]["1"]["late_bit"] == 5
    pending = plan(0, 1, 20, delay: 100)
    assert pending["demands"]["d"]["censored_pending_bit"] == 1
    assert pending["demands"]["d"]["unmet"] == 0
    assert pending["demands"]["d"]["met"] == :null
    assert l["demands"]["d"]["met"] == false
  end

  test "a higher priority live link protects its start only when it can use committed data" do
    l = plan(12, 1, 25)
    assert l["attempts"]["capture_guard_refusals"] == 1
    assert [%{"starts_at_s" => 25, "volume_bit" => 12}] = l["sessions"]
    assert [%{"reason" => "undated_preload"}] = l["inventory"]["sat"]["products"]
    assert plan(3, 1, 25)["attempts"]["capture_guard_refusals"] == 0
  end

  test "the guard caps playback and the resumed session crosses a FIFO boundary" do
    l = plan(80, 3, 0)
    assert [%{"ends_at_s" => 17}, %{"starts_at_s" => 24}] = l["sessions"]
    assert l["attempts"]["capture_caps"] > 0
    assert [a, b, c] = l["inventory"]["sat"]["slices"]
    assert a["volume_bit"] == 68
    assert b["source_activity_id"] == :null
    assert b["ends_at_s"] == 27
    assert c["starts_at_s"] == 27
    assert c["source_activity_id"] == "image"
  end

  test "fixed volume service also waits for capture and does not spend the next period early" do
    l = plan(0, 1, 0, target: %{"kind" => "volume_bit", "amount" => 8, "period_s" => 25})
    assert Enum.map(l["sessions"], & &1["starts_at_s"]) == [24, 25, 50, 75]
    assert l["demands"]["d"]["unmet"] == 8
  end

  test "a refusal promotes only the earliest strictly later pass and wakes playback" do
    l = plan(0, 1, 0, alternatives: [50, 20, 10, 32], refuse: ["image"])
    assert l["attempts"]["capture_reassignments"] == 1
    assert [%{"activity_id" => "retry-32"}] = l["inventory"]["sat"]["products"]
    assert [%{"starts_at_s" => 36}] = l["sessions"]

    bounded = plan(0, 1, 0, alternatives: [32, 50], refuse: ["image", "retry-32"])
    assert bounded["attempts"]["capture_trials"] == 2
    assert bounded["sessions"] == []
    past = plan(0, 1, 0, alternatives: [10, 20], refuse: ["image"])
    assert past["attempts"]["capture_reassignments"] == 0
  end

  test "a protected link can finish before a later pass on the same spacecraft" do
    l = plan(12, 1, 25, alternatives: [40])
    assert l["attempts"]["capture_guard_refusals"] == 1
    assert l["attempts"]["capture_reassignments"] == 1
    assert l["attempts"]["capture_trials"] == 1
    assert [%{"starts_at_s" => 25}, %{"starts_at_s" => 44}] = l["sessions"]
  end

  test "promoted images still yield to a live higher priority session" do
    l = plan(12, 1, 35, alternatives: [32], refuse: ["image"])
    assert l["attempts"]["capture_reassignments"] == 1
    assert l["attempts"]["capture_guard_refusals"] == 1
    assert l["attempts"]["capture_trials"] == 1
    assert [%{"starts_at_s" => 35}] = l["sessions"]
  end
end
