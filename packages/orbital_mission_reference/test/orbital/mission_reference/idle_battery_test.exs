defmodule Orbital.MissionReference.IdleBatteryTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ConstellationScaling
  alias Orbital.{MissionReference.Attitude.Reference, MissionAnalysis.Attitude.Report}

  @opts [refined_screen: true, limb_intervals: true, beam_intervals: true, include_samples: false]

  test "idle bounds enclose every reference cadence and preserve scheduled battery checks" do
    {mission, study} = ConstellationScaling.distinct_inputs!(6)
    exact = Reference.run!(mission, study, @opts)
    bounded = Reference.run!(mission, study, Keyword.put(@opts, :idle_battery_bounds, true))

    for k <- ~w(activities opportunities selection_decisions requests remaining_resource_budgets),
        do: assert(exact[k] == bounded[k])

    assert Map.delete(exact["attitude_planning"], "resource_feasibility") ==
             Map.delete(bounded["attitude_planning"], "resource_feasibility")

    a = exact["attitude_planning"]["resource_feasibility"]
    b = bounded["attitude_planning"]["resource_feasibility"]
    assert a["status"] == b["status"]
    assert b["model_evaluation_count"] < a["model_evaluation_count"]
    assert Report.markdown(bounded) =~ "idle bound"
    scheduled = Enum.map(bounded["activities"], & &1["asset_id"])

    for {id, row} <- b["assets"] do
      [old] = a["assets"][id]["models"]
      [new] = row["models"]

      if id in scheduled do
        assert old == new
      else
        assert new["status"] == old["status"] and new["status"] == "supported"
        cert = new["reserve_certificate"]
        assert cert["lower_reserve_margin_wh"] > 0
        assert cert["maximum_unserved_wh"] == 0
        assert new["levels"] == []
        assert new["state_comparison"]["status"] == "bounded_only"

        for level <- old["levels"] do
          range = level["state_extrema"]["energy_wh"]
          assert range["min"] >= cert["lower_energy_wh"]
          assert range["max"] <= cert["upper_energy_wh"]
          assert level["final_state"]["unserved_wh"] == 0
        end
      end
    end
  end

  test "each certificate consumes one evaluation from the configured resource budget" do
    {mission, study} = ConstellationScaling.distinct_inputs!(6)
    opts = Keyword.put(@opts, :idle_battery_bounds, true)
    report = Reference.run!(mission, study, opts)
    count = report["attitude_planning"]["resource_feasibility"]["model_evaluation_count"]
    capped = put_in(study, ["resources", "max_evaluations"], count)
    assert Reference.run!(mission, capped, opts)["activities"] == report["activities"]

    assert_raise ArgumentError, ~r/resource_evaluation_budget_exhausted/, fn ->
      Reference.run!(mission, put_in(capped, ["resources", "max_evaluations"], count - 1), opts)
    end
  end

  test "an idle reserve crossing and unknown panel configuration retain full replay evidence" do
    {mission, study} = ConstellationScaling.distinct_inputs!(6)

    study =
      study
      |> put_in(
        ["path_constraints", "assets", "demo-2", "modes", "standby", "power_load_w"],
        5000
      )
      |> put_in(
        ["resources", "assets", "demo-4", Access.at(0), "configuration", "max_discharge_bus_w"],
        0
      )
      |> put_in(
        [
          "resources",
          "assets",
          "demo-4",
          Access.at(0),
          "configuration",
          "generation",
          "bus_efficiency"
        ],
        0
      )
      |> update_in(["resources", "assets", "demo-3"], fn [battery] ->
        [
          put_in(
            battery,
            ["configuration", "generation", "panels", Access.at(0), "area_m2"],
            :null
          )
        ]
      end)

    opts = Keyword.put(@opts, :service_unavailable_asset_ids, ["demo-2", "demo-3", "demo-4"])

    assets = fn options ->
      Reference.run!(mission, study, options)["attitude_planning"]["resource_feasibility"][
        "assets"
      ]
    end

    exact = assets.(opts)
    bounded = assets.(Keyword.put(opts, :idle_battery_bounds, true))

    bounded_opts = Keyword.put(opts, :idle_battery_bounds, true)
    config = ["resources", "assets", "demo-4", Access.at(0), "configuration"]

    certificate = fn modified ->
      report = Reference.run!(mission, modified, bounded_opts)
      [model] = report["attitude_planning"]["resource_feasibility"]["assets"]["demo-4"]["models"]
      model["reserve_certificate"]
    end

    unlimited = certificate.(update_in(study, config, &Map.delete(&1, "max_discharge_bus_w")))
    assert is_map(unlimited) and unlimited["maximum_load_w"] > 0

    assert certificate.(
             put_in(study, config ++ ["max_discharge_bus_w"], unlimited["maximum_load_w"])
           ) == unlimited

    assert bounded["demo-4"]["status"] == "violated"
    assert exact["demo-4"] == bounded["demo-4"]
    refute hd(bounded["demo-4"]["models"])["reserve_certificate"]

    for {id, status} <- [{"demo-2", "violated"}, {"demo-3", "unknown"}] do
      assert exact[id] == bounded[id]
      assert bounded[id]["status"] == status
      [model] = bounded[id]["models"]
      refute Map.has_key?(model, "reserve_certificate")
      for level <- model["levels"], do: assert(is_map(level["first_issue"]))
    end
  end
end
