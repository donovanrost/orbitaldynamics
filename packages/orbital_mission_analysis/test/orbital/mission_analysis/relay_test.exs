defmodule Orbital.MissionAnalysis.RelayTest do
  use ExUnit.Case, async: true

  alias Orbital.MissionAnalysis.Scheduling.{
    StaticEvaluator,
    SiteService,
    Relay,
    Coverage,
    SharedDemand
  }

  def site_service(r), do: r.parameters["site_service"]
  def contributions(times, fun), do: {:ok, Enum.map(times, &{fun.(&1), [&1]})}

  defp run(windows, screen, overlap \\ 2) do
    c = %{
      "intervals" => [[0.0, 14.5]],
      "requested" => [0, 14.5],
      "max_gap_s" => 0,
      "max_shortfall_s" => 0,
      "handover_overlap_s" => overlap
    }

    r = %{
      id: "r",
      subject: %{id: "s"},
      model: __MODULE__,
      starts_at_s: 0.0,
      ends_at_s: 14.5,
      duration_s: 2,
      resource_costs: %{},
      activity_type: "hold",
      value: 1,
      parameters: %{"site_service" => %{"target" => %{"value" => 2}, "coverage" => c}}
    }

    assets =
      for {id, _, _, _} <- windows,
          do: %{id: id, resource_budgets: %{}, capabilities: %{__MODULE__ => %{}}}

    rows =
      for {id, a, b, _} <- windows,
          do: %{
            "id" => id,
            "request_id" => "r",
            "asset_id" => id,
            "starts_at_s" => a,
            "ends_at_s" => b
          }

    sessions = Map.new(windows, fn {id, _, _, fun} -> {{id, "r"}, fun} end)

    opts = %{
      sites: %{"s" => %{"priority" => 1, "service" => %{"kind" => "coverage", "seconds" => 14.5}}},
      site_change_s: 0,
      workers: 1,
      coverage_screen: screen
    }

    at = fn _, t -> {:ok, t} end
    assert SiteService.validate!([r], opts)

    assert {:ok, bookings, _, _, {:sets, nil, stats}} =
             StaticEvaluator.evaluate(assets, [r], {:sets, rows, opts, sessions, at}, 0, [], true)

    replay = fn acts -> SiteService.report([r], acts, assets, sessions, opts, at) end

    ledger = %{
      "selected" =>
        Enum.sort(Enum.map(bookings, &(&1["id"] |> String.replace_prefix("activity:", "")))),
      "coverage" => stats["coverage"],
      "met_count" => if(stats["coverage"]["s"]["met"], do: 1, else: 0),
      "unmet_s" => %{"s" => stats["coverage"]["s"]["shortfall_s"]},
      "credited_s" => %{"s" => stats["coverage"]["s"]["covered_s"]},
      "delivered_s" => %{"s" => stats["coverage"]["s"]["covered_s"]}
    }

    SiteService.verify_ledger!(replay.(bookings), bookings, ledger)
    {bookings, stats, fn acts -> SiteService.verify_ledger!(replay.(acts), acts, ledger) end}
  end

  test "the optimistic screen preserves a feasible relay with simultaneous departures" do
    one = fn _ -> 1 end
    two = fn _ -> 2 end
    windows = [{"a", 0, 6, one}, {"b", 0, 6, one}, {"c", 4, 10, two}, {"d", 8, 14.5, two}]
    {acts, stats, verify} = run(windows, true)
    assert {^acts, _, _} = run(windows, false)
    assert %{"covered_s" => 14.5, "met" => true, "handovers" => [_, _]} = stats["coverage"]["s"]
    assert stats["screen_rejections"] == []

    for bad <- [
          tl(acts),
          update_in(acts, [Access.at(2), "starts_at_s"], &(&1 + 3)),
          update_in(acts, [Access.at(2), "starts_at_s"], &(&1 + 1))
        ] do
      assert_raise ArgumentError, ~r/replay/, fn -> verify.(bad) end
    end
  end

  test "rising light and a fractional tail are counted even after acceptance is impossible" do
    windows = [{"a", 0, 14.5, fn t -> if t < 3 or t == 9, do: 0, else: 2 end}]
    {[_], stats, _} = run(windows, false)

    assert %{
             "met" => false,
             "covered_s" => 9.5,
             "gaps" => [%{"length_s" => 3.0}, %{"length_s" => 2.0}]
           } = stats["coverage"]["s"]

    assert {[], %{"screen_rejections" => ["s"]}, _} = run(windows, true)
  end

  test "touching passes need no guard at zero and cannot hide a simultaneous departure" do
    f = fn _ -> 2 end
    windows = [{"a", 0, 7, f}, {"b", 7, 14.5, f}]
    {_, zero, _} = run(windows, false, 0)
    assert zero["coverage"]["s"]["met"]
    {_, guard, _} = run(windows, false)

    assert %{"gaps" => [], "met" => false, "handovers" => [%{"overlap_met" => false}]} =
             guard["coverage"]["s"]
  end

  test "shortfall budgets apply per component and quota intervals union partially overlapping spans" do
    c = %{
      "intervals" => [[0, 2], [4, 7]],
      "requested" => [0, 7],
      "max_gap_s" => 3,
      "max_shortfall_s" => 5,
      "handover_overlap_s" => 0
    }

    assert Coverage.measure(c, [], 1)["met"]
    assert Relay.possible?([], c, 1)
    refute Relay.possible?([], Map.put(c, "max_gap_s", 2), 1)
    refute Coverage.measure(Map.put(c, "max_shortfall_s", 4), [], 1)["met"]

    bookings =
      for {a, b} <- [{0, 4}, {2, 5}],
          do: %{"site" => "s", "id" => to_string(a), "start_s" => a, "end_s" => b}

    assert SharedDemand.summary(bookings, %{
             "s" => %{"service" => %{"seconds" => 6}, "priority" => 1}
           })["delivered_s"] == %{"s" => 5}
  end
end
