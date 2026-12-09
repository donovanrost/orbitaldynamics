defmodule Orbital.Bench.ContestedServiceTest do
  use ExUnit.Case, async: true

  test "exhaustive optimum for the contested service fixture" do
    fixture =
      Path.join(__DIR__, "fixtures/scheduling/contested_service.json")
      |> File.read!()
      |> :json.decode()

    subsets =
      Enum.reduce(fixture["windows"], [[]], fn window, sets ->
        sets ++ Enum.map(sets, &[window | &1])
      end)

    assert length(subsets) == 32

    optimum =
      subsets
      |> Enum.filter(&feasible?(&1, fixture["site_change_slew_and_settle_s"]))
      |> Enum.map(&score(&1, fixture["sites"]))
      |> Enum.min_by(&{-&1["weighted_score"], &1["selected"]})

    assert optimum == fixture["expected"]

    for workers <- [1, 2, 4] do
      assert Orbital.MissionAnalysis.Scheduling.SharedDemand.plan!(
               Enum.reverse(fixture["windows"]),
               fixture["sites"],
               fixture["site_change_slew_and_settle_s"],
               workers
             ) == optimum
    end

    # Also exercise the production worker/merge path with the same contested
    # component, embedded in a larger fleet with no demand for its other slots.
    padding =
      for i <- 1..12,
          do: %{
            "id" => "unused-#{i}",
            "asset" => "unused-#{i}",
            "site" => "idle",
            "start_s" => 0,
            "end_s" => 1
          }

    sites = Map.put(fixture["sites"], "idle", %{"demand_s" => 0, "priority" => 0})

    for workers <- [1, 2, 4] do
      result =
        Orbital.MissionAnalysis.Scheduling.SharedDemand.plan!(
          padding ++ fixture["windows"],
          sites,
          2,
          workers
        )

      assert result["selected"] == optimum["selected"]
      assert result["weighted_score"] == optimum["weighted_score"]
      assert Map.take(result["credited_s"], ["red", "blue"]) == optimum["credited_s"]
    end
  end

  test "a flexible spacecraft leaves the higher-priority booking for the only other provider" do
    sites = %{
      "red" => %{"demand_s" => 4, "priority" => 2},
      "blue" => %{"demand_s" => 4, "priority" => 1}
    }

    rows =
      for {asset, site} <- [{"a", "red"}, {"a", "blue"}, {"b", "red"}],
          do: %{
            "id" => asset <> site,
            "asset" => asset,
            "site" => site,
            "start_s" => 0,
            "end_s" => 4
          }

    suffix = String.duplicate("x", 256)
    rows = Enum.map(rows, &Map.update!(&1, "id", fn id -> id <> suffix end))
    result = Orbital.MissionAnalysis.Scheduling.SharedDemand.plan!(rows, sites, 2, 2)
    assert result["selected"] == ["ablue" <> suffix, "bred" <> suffix]
    assert result["weighted_score"] == 12
  end

  test "long schedules respect the same-site separation at equal event epochs" do
    sites = %{"s" => %{"demand_s" => 200, "priority" => 1}}

    windows =
      for i <- 0..199,
          do: %{
            "id" => "w-#{i}",
            "site" => "s",
            "asset" => "sat",
            "start_s" => i,
            "end_s" => i + 1
          }

    result = Orbital.MissionAnalysis.Scheduling.SharedDemand.plan!(windows, sites, 2, 2, 1)
    assert result["credited_s"]["s"] == 100
    assert result["selected"] == Enum.sort(for i <- 0..198//2, do: "w-#{i}")
  end

  test "non-overlapping opportunities still compete for daily demand across worker groups" do
    sites = Map.new(~w(a b c), &{&1, %{"demand_s" => 2, "priority" => 1}})

    windows =
      for i <- 0..14 do
        id = "sat-#{i |> Integer.to_string() |> String.pad_leading(2, "0")}"

        %{
          "asset" => id,
          "id" => id,
          "site" => Enum.at(~w(a b c), rem(i, 3)),
          "start_s" => i * 10,
          "end_s" => i * 10 + 2
        }
      end

    for workers <- [1, 2, 4] do
      result =
        Orbital.MissionAnalysis.Scheduling.SharedDemand.plan!(
          Enum.reverse(windows),
          sites,
          1,
          workers
        )

      assert result["selected"] == ~w(sat-00 sat-01 sat-02)
      assert result["weighted_score"] == 6
    end
  end

  defp feasible?(windows, transition_s) do
    windows
    |> Enum.group_by(& &1["asset"])
    |> Enum.all?(fn {_, timeline} ->
      timeline
      |> Enum.sort_by(& &1["start_s"])
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.all?(fn [a, b] ->
        gap = if a["site"] == b["site"], do: 0, else: transition_s
        a["end_s"] + gap <= b["start_s"]
      end)
    end)
  end

  defp score(windows, sites) do
    delivered =
      Map.new(sites, fn {id, _} ->
        {id, Enum.sum(for w <- windows, w["site"] == id, do: w["end_s"] - w["start_s"])}
      end)

    credited = Map.new(sites, fn {id, site} -> {id, min(delivered[id], site["demand_s"])} end)

    %{
      "selected" => Enum.sort(Enum.map(windows, & &1["id"])),
      "delivered_s" => delivered,
      "credited_s" => credited,
      "unmet_s" => Map.new(sites, fn {id, site} -> {id, site["demand_s"] - credited[id]} end),
      "weighted_score" => Enum.sum(for {id, site} <- sites, do: site["priority"] * credited[id])
    }
  end
end
