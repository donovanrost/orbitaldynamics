defmodule Orbital.MissionAnalysis.SiteSetsTest do
  use ExUnit.Case, async: true

  alias Orbital.MissionAnalysis.Scheduling.{SiteService, SiteSets, StaticEvaluator}

  def site_service(_), do: %{"target" => %{"value" => 3.0}}

  def contributions(times, sign) do
    {:ok, Enum.map(times, fn t -> {1.5 + sign * (t - 1.25), [t]} end)}
  end

  test "a failed site trial restores the caller's binary collection threshold" do
    threshold = fn -> elem(Process.info(self(), :garbage_collection), 1)[:min_bin_vheap_size] end

    request = %{
      id: "r",
      subject: %{id: "site"},
      model: __MODULE__,
      starts_at_s: 0,
      duration_s: 1,
      resource_costs: %{}
    }

    row = %{
      "id" => "o",
      "request_id" => "r",
      "asset_id" => "a",
      "starts_at_s" => 0,
      "ends_at_s" => 1
    }

    options = %{sites: %{"site" => %{"priority" => 1, "service" => %{"seconds" => 1}}}}

    for {words, bytes} <- [{46_422, 0}, {46_422, 32 * 1024 * 1024}, {8_000_000, 0}] do
      cache = %{route_screens: true, detour_provider_bytes: bytes}
      initial = {:ok, [], [], %{"a" => %{}}, cache}
      Process.flag(:min_bin_vheap_size, words)
      before = threshold.()
      at = fn _, _ -> throw({:sample, threshold.()}) end

      assert {:sample, during} =
               catch_throw(
                 SiteSets.run(
                   [row],
                   %{"r" => request},
                   %{"a" => %{}},
                   %{},
                   options,
                   0,
                   at,
                   initial,
                   nil
                 )
               )

      assert during >= div(bytes + 4 * 1024 * 1024, :erlang.system_info(:wordsize))
      if words == 8_000_000, do: assert(during == before)
      assert threshold.() == before
    end
  end

  test "an empty queue keeps protected commitments outside the physical trial counters" do
    asset = %{id: "a", resource_budgets: %{}}

    request = %{
      id: "r",
      subject: %{id: "site"},
      starts_at_s: 0,
      duration_s: 2,
      activity_type: "observe",
      value: 1,
      resource_costs: %{}
    }

    pin = %{
      "request_id" => "r",
      "asset_id" => "a",
      "starts_at_s" => 0,
      "ends_at_s" => 2,
      "opportunity" => %{"id" => "prior"}
    }

    options = %{sites: %{"site" => %{"service" => %{"seconds" => 2}}}}
    input = {:sets, [], options, %{}, nil}

    assert {:ok, [booking], [decision], _, {:sets, nil, stats}} =
             StaticEvaluator.evaluate([asset], [request], input, 0, [pin], true)

    assert decision == Orbital.MissionAnalysis.Scheduling.Commitments.decision(booking)
    assert stats["committed_by_size"] == %{}
    assert Enum.all?(Map.delete(stats, "committed_by_size"), fn {_, n} -> n == 0 end)
  end

  test "opposite slopes meet the target throughout a fractional cell and stop at the shared cap" do
    assets =
      for id <- ["left", "right"],
          do: %{id: id, resource_budgets: %{}, capabilities: %{__MODULE__ => %{}}}

    requests =
      for {id, t} <- [{"first", 0.0}, {"next", 2.5}] do
        %{
          id: id,
          subject: %{id: "site"},
          starts_at_s: t,
          ends_at_s: t + 2.5,
          duration_s: 2.5,
          activity_type: "observe",
          model: __MODULE__,
          value: 1,
          resource_costs: %{}
        }
      end

    rows =
      for r <- requests, a <- assets do
        %{
          "id" => r.id <> a.id,
          "request_id" => r.id,
          "asset_id" => a.id,
          "starts_at_s" => r.starts_at_s,
          "ends_at_s" => r.ends_at_s
        }
      end

    options = %{
      sites: %{
        "site" => %{"priority" => 1, "service" => %{"kind" => "time_at_target", "seconds" => 2}}
      },
      site_change_s: 0
    }

    sessions = %{{"left", "first"} => 1, {"right", "first"} => -1}

    state_at = fn _, t ->
      assert t <= 2.5
      {:ok, t}
    end

    input = {:sets, rows, options, sessions, state_at}

    assert {:ok, bookings, _, _, _} =
             StaticEvaluator.evaluate(assets, requests, input, 0, [], true)

    assert length(bookings) == 2

    assert [%{"sums" => [3.0, 3.0, 3.0, 3.0], "times_s" => [+0.0, 1.0, 2.0, 2.5]}] =
             SiteService.report(requests, bookings, assets, sessions, options, state_at)["site"][
               "spans"
             ]
  end
end
