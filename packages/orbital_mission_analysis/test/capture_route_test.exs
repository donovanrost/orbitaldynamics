defmodule Orbital.MissionAnalysis.CaptureRouteTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Scheduling.{Captures, SharedDemand}

  defp window(asset, site, start, costs \\ %{"image" => 1}) do
    %{
      "asset" => asset,
      "site" => site,
      "start_s" => start,
      "end_s" => start + 0.1,
      "id" => "#{asset}-#{site}-#{start}",
      costs: costs,
      credit: 0.1
    }
  end

  defp route(rows, balances) do
    sites = Map.new(rows, &{&1["site"], %{"priority" => 1, "demand_s" => 0.1}})
    plan = fn n -> SharedDemand.capture_route(rows, sites, 1, n, 0, balances) end
    {selected, trimmed} = plan.(1)
    assert {selected, trimmed} == plan.(4)
    {Enum.sort(Enum.map(selected, &{&1["asset"], &1["site"]})), trimmed}
  end

  defp choices do
    [window("a", "x", 0), window("a", "y", 2), window("a", "z", 4), window("b", "x", 2)]
  end

  @budgets %{"a" => %{"image" => 2}, "b" => %{"image" => 1}}
  test "small joint search and large routes leave the movable site to the second spacecraft" do
    expected = [{"a", "y"}, {"a", "z"}, {"b", "x"}]
    assert {^expected, 0} = route(choices(), @budgets)
    extra = for t <- 1..10, do: window("a", "x", 10 * t)
    assert {^expected, 1} = route(extra ++ choices(), @budgets)
  end

  test "disjoint routes in the same worker wave keep their own budgets" do
    rows = for asset <- ["a", "b"], t <- 1..8, do: window(asset, "#{asset}#{t}", 2 * t)
    assert {[{"a", "a1"}, {"a", "a2"}, {"b", "b1"}], 13} = route(rows, @budgets)
  end

  test "a site cannot move to an undeclared or exhausted budget" do
    for balance <- [%{}, %{"image" => 0}] do
      {selected, _} = route(choices(), %{@budgets | "b" => balance})
      assert length(selected) == 2
      assert Enum.all?(selected, &(elem(&1, 0) == "a"))
    end
  end

  test "fractional durations at large epochs still satisfy the whole site" do
    rows = for t <- 1..14, do: window("a", "x", 1.0e9 + t)

    for n <- [2, 14] do
      assert {[{"a", "x"}], 0} = route(Enum.take(rows, n), @budgets)
    end
  end

  test "multiple budgets retain independent services when one resource runs out" do
    rows = for t <- 1..13, do: window("a", "x#{t}", 2 * t, %{"image" => 1, "power" => 0.5})
    other = window("a", "z", 30, %{"power" => 0.5})

    assert {[{"a", "x1"}, {"a", "z"}], 12} =
             route([other | rows], %{"a" => %{"image" => 1, "power" => 1}})
  end

  test "a promotion cannot spend a pending token or break the next site-change gap" do
    requests =
      Map.new(["x", "y"], fn site ->
        {site, %{subject: %{id: site}, duration_s: 1, resource_costs: %{"image" => 1}, value: 1}}
      end)

    config = %{
      "priorities" => %{"x" => 1, "y" => 1},
      "site_change_s" => 2,
      "capture_guard_s" => 0
    }

    policy = %{inventory: %{}, plan: %{"captures" => config}, start: 0, stop: 100}

    for {time, budget, allowed} <- [{10, 1, false}, {18, 2, false}, {17, 2, true}] do
      rows =
        for {asset, id, t} <- [{"a", "x", 1}, {"b", "x", time}, {"b", "y", 20}] do
          %{
            "id" => asset <> id,
            "asset_id" => asset,
            "request_id" => id,
            "starts_at_s" => t,
            "ends_at_s" => t + 1
          }
        end

      balances = put_in(@budgets, ["b", "image"], budget)
      c = Captures.prepare(policy, rows, requests, 0, balances)
      refused = c.proposals[{:capture, "ax"}]
      result = Captures.reassign(c, refused, balances, %{}, 0)

      if allowed do
        assert {%{asset: "b"}, %{pending: %{"b" => [%{start: 17}, %{start: 20}]}}} = result
      else
        assert is_nil(result)
      end
    end
  end
end
