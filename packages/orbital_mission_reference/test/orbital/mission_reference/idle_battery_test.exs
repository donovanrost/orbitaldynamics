defmodule Orbital.MissionReference.IdleBatteryTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ConstellationScaling
  alias Orbital.{MissionReference.Attitude.Reference, MissionAnalysis.Attitude.Report}

  @opts [
    refined_screen: true,
    limb_intervals: true,
    interval_checks: ["reflected_beam"],
    include_samples: false
  ]

  test "idle bounds enclose every reference cadence and preserve scheduled battery checks" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)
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

  test "terminal slew followed by a sunlit hold certifies below the sampled minimum" do
    {mission, study} = ConstellationScaling.fleet_day_inputs!("mixed", 1, 1)

    # The fleet now starts at park. Exercise a nonzero acquisition explicitly.
    alias Orbital.Foundation.Quaternion
    path = ["attitude", "assets", "demo-1", "initial", "quaternion_wxyz"]

    study =
      update_in(study, path, fn q ->
        Quaternion.multiply(Quaternion.new!(q), Quaternion.increment({1.0, 0.0, 0.0}))
        |> Tuple.to_list()
      end)

    mission =
      mission
      |> Map.drop(["constellation", "demand_distribution"])
      |> Map.merge(%{"duration_s" => 7200, "requests" => []})

    study =
      study
      |> put_in(["horizon", "ends_at_s"], mission["epoch_s"] + 7200)
      |> put_in(["path_constraints", "assets", "demo-1", "activity_modes"], %{})
      |> put_in(["resources", "sample_steps_s"], [30, 10])
      |> put_in(["resources", "max_intervals_per_asset"], 10000)
      |> put_in(["resources", "max_evaluations"], 1_000_000)
      |> put_in(["attitude", "max_evaluations"], 1_000_000)
      |> put_in(["path_constraints", "max_samples_per_segment"], 10000)
      |> put_in(["path_constraints", "sample_steps_s"], [30, 10])
      |> put_in(["path_constraints", "max_evaluations"], 1_000_000)

    run = fn study, options ->
      report = Reference.run!(mission, study, options)
      [model] = report["attitude_planning"]["resource_feasibility"]["assets"]["demo-1"]["models"]
      model
    end

    opts = Keyword.put(@opts, :anchor_step_s, 30)
    sampled = run.(study, opts)
    bounded_opts = Keyword.put(opts, :idle_battery_bounds, true)
    certified = run.(study, bounded_opts)
    assert %{"reserve_certificate" => bound, "levels" => []} = certified
    assert bound["credited_sunlight_s"] > 0

    assert Enum.any?(
             bound["phase_bounds"],
             &(&1["phase"] == "slew_accelerate" and &1["minimum_lit_generation_w"] == 0)
           )

    for level <- sampled["levels"] do
      assert level["status"] == "supported"
      assert bound["lower_energy_wh"] <= level["state_extrema"]["energy_wh"]["min"]
    end

    lowest = Enum.min_by(sampled["levels"], & &1["state_extrema"]["energy_wh"]["min"])

    tight =
      put_in(
        study,
        ["resources", "assets", "demo-1", Access.at(0), "configuration", "reserve_wh"],
        lowest["state_extrema"]["energy_wh"]["min"] + 0.001
      )

    assert %{"status" => "violated"} = run.(tight, bounded_opts)

    tiny_grid = put_in(study, ["resources", "max_intervals_per_asset"], 1)
    assert %{"status" => "unknown"} = run.(tiny_grid, bounded_opts)
  end

  test "inverse-square idle certificate bounds generation at every sampled cadence" do
    {m, s} = ConstellationScaling.fleet_inputs!("illumination", 6)
    path = ["resources", "assets", "demo-2", Access.at(0), "configuration", "generation"]

    s =
      update_in(s, path, fn g ->
        g
        |> Map.delete("solar_irradiance_w_m2")
        |> Map.put("irradiance", %{
          "kind" => "inverse_square",
          "reference_distance_km" => 149_597_870.7,
          "reference_irradiance_w_m2" => 1361
        })
      end)

    model = fn opts ->
      Reference.run!(m, s, Keyword.put(opts, :service_unavailable_asset_ids, ["demo-2"]))
      |> get_in([
        "attitude_planning",
        "resource_feasibility",
        "assets",
        "demo-2",
        "models",
        Access.at(0)
      ])
    end

    assert %{"reserve_certificate" => %{"maximum_generation_w" => upper}, "levels" => []} =
             model.(Keyword.put(@opts, :idle_battery_bounds, true))

    measured =
      for level <- model.(include_samples: true)["levels"],
          sample <- level["samples"],
          watts = sample["metrics"]["generation_w"],
          is_number(watts),
          do: watts

    assert measured != []
    assert Enum.max(measured) <= upper
  end

  test "idle recorder bound covers exact storage in either model order and falls back on overload" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)
    id = "demo-2"

    row = %{
      "id" => "recorder",
      "model" => "data_storage",
      "configuration" => %{
        "initial_bit" => 100,
        "capacity_bit" => 1_000_000,
        "max_write_bit_s" => 200,
        "max_read_bit_s" => 150
      }
    }

    study =
      study
      |> update_in(["resources", "assets", id], &[row | &1])
      |> update_in(
        ["path_constraints", "assets", id, "modes"],
        &Map.new(&1, fn {k, v} -> {k, Map.put(v, "data_rate_bit_s", 10)} end)
      )

    opts = Keyword.put(@opts, :service_unavailable_asset_ids, [id])

    recorder = fn s, o ->
      report = Reference.run!(mission, s, o)
      hd(report["attitude_planning"]["resource_feasibility"]["assets"][id]["models"])
    end

    exact = recorder.(study, opts)
    certified = Keyword.put(opts, :idle_battery_bounds, true)
    bounded = recorder.(study, certified)
    assert bounded["levels"] == []
    assert bounded["resolution_status"] == "certified_by_storage_bound"

    for level <- exact["levels"],
        do:
          assert(
            level["state_extrema"]["stored_bit"]["max"] <=
              bounded["reserve_certificate"]["upper_stored_bit"]
          )

    overloaded =
      put_in(
        study,
        ["resources", "assets", id, Access.at(0), "configuration", "max_write_bit_s"],
        5
      )

    assert recorder.(overloaded, certified)["status"] == "violated"

    standby = ["path_constraints", "assets", id, "modes", "standby"]

    for params <- [
          Map.delete(get_in(study, standby), "data_rate_bit_s"),
          Map.put(get_in(study, standby), "data_rate_bit_s", :null),
          Map.put(get_in(study, standby), "downlink_rate_cap_bit_s", :null)
        ] do
      replay = recorder.(put_in(study, standby, params), certified)
      assert replay["status"] == "unknown"
      refute replay["reserve_certificate"]
    end

    tight =
      put_in(
        study,
        ["resources", "assets", id, Access.at(0), "configuration", "reserve_bit"],
        999_900
      )

    assert recorder.(tight, certified)["status"] == "violated"
  end

  test "each certificate consumes one evaluation from the configured resource budget" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)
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
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)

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
