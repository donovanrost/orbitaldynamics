defmodule Orbital.MissionAnalysis.SiteSetsTest do
  use ExUnit.Case, async: true

  alias Orbital.MissionAnalysis.Scheduling.{SiteService, StaticEvaluator}

  def site_service(_), do: %{"target" => %{"value" => 3.0}}

  def contributions(times, sign) do
    {:ok, Enum.map(times, fn t -> {1.5 + sign * (t - 1.25), [t]} end)}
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

    assert [%{"sums" => [3.0, 3.0, 3.0, 3.0], "times_s" => [0.0, 1.0, 2.0, 2.5]}] =
             SiteService.report(requests, bookings, assets, sessions, options, state_at)["site"][
               "spans"
             ]
  end
end
