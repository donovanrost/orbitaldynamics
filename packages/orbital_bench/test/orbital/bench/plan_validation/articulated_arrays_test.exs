defmodule Orbital.Bench.PlanValidation.ArticulatedArraysTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.{ReferenceMission, Attitude.Reference}
  alias Orbital.MissionReference.PlanRevision
  alias Orbital.MissionVerification.PlanValidation.Checker
  @id "synthetic-array"
  @models ["resources", "assets", "demo-1"]
  defp configuration, do: @models ++ [Access.at(0), "configuration"]
  defp panel, do: configuration() ++ ["generation", "panels", Access.at(0)]
  @modes ~w(path_constraints assets demo-1 modes)
  @report ~w(attitude_planning resource_feasibility assets demo-1 models)
  defp load(name),
    do:
      ReferenceMission.load!(
        Application.app_dir(:orbital_mission_reference, "priv/studies/#{name}.json")
      )

  setup_all do
    mission =
      load("reference_energy")
      |> put_in(["requests", Access.at(1), "starts_at_s"], 820_497_661)
      |> put_in(["requests", Access.at(1), "ends_at_s"], 820_497_681)

    fixed =
      load("illumination_solar")
      |> put_in(["resources", "sample_steps_s"], [60, 20, 5, 1, 0.25])
      |> put_in(configuration() ++ ["reserve_wh"], 24)

    joint = %{
      "axis_body" => [0, 1, 0],
      "min_deg" => -170,
      "max_deg" => 170,
      "initial_deg" => 0,
      "park_deg" => 0,
      "max_rate_deg_s" => 5,
      "max_accel_deg_s2" => 1
    }

    track = put_in(fixed, panel() ++ ["drive"], %{"joints" => [joint]})
    %{mission: mission, fixed: fixed, track: track}
  end

  test "tracking clears reserve on every cadence while fixed and mode-held drives lose the booking",
       c do
    held =
      update_in(c.track, @modes, fn ms ->
        Map.new(ms, fn {k, m} ->
          {k, Map.put(m, "array_commands", %{@id => %{"kind" => "hold"}})}
        end)
      end)

    for study <- [c.fixed, held], do: assert(Reference.run!(c.mission, study)["activities"] == [])
    r = Reference.run!(c.mission, c.track)
    assert [%{"request_id" => "illumination-north"}] = r["activities"]
    [model] = get_in(r, @report)
    assert length(model["levels"]) == 5

    for l <- model["levels"] do
      assert l["state_extrema"]["energy_wh"]["min"] > 25.9
      drive = l["final_state"]["arrays"][@id]
      assert drive["peak_rate_deg_s"] <= 5 * (1 + 1.0e-12)
      assert drive["peak_accel_deg_s2"] <= 1
      assert drive["joint_limited_s"] > 130
      assert drive["cosine_loss"] < 0.43
      assert Enum.any?(l["samples"], &(&1["phase"] == "activity"))
      assert Enum.any?(l["samples"], &(&1["phase"] == "slew_accelerate"))
    end

    [fine, previous | _] = Enum.reverse(model["levels"])
    assert_in_delta fine["final_state"]["energy_wh"], previous["final_state"]["energy_wh"], 0.022

    assert_in_delta fine["final_state"]["arrays"][@id]["cosine_loss"],
                    previous["final_state"]["arrays"][@id]["cosine_loss"],
                    0.0013
  end

  test "a full winding changes no normal but violates intersample kinematics", c do
    study =
      c.track
      |> put_in(panel() ++ ["drive", "joints", Access.at(0), "max_deg"], 540)
      |> put_in(["resources", "sample_steps_s"], [1])

    snapshot = PlanRevision.Reference.create!(c.mission, study)
    assert Checker.snapshot(snapshot)["status"] == "passed"

    path =
      ["payload", "report"] ++
        @report ++
        [
          Access.at(0),
          "levels",
          Access.at(0),
          "samples",
          Access.at(3),
          "metrics",
          "generation_evidence",
          "panels",
          Access.at(0),
          "drive",
          "angles_deg",
          Access.at(0)
        ]

    changed =
      update_in(snapshot, path, &(&1 + 360))
      |> Orbital.MissionReference.IndependentPlanFixture.rehash()

    issues = Checker.snapshot(changed)["issues"]
    assert Enum.any?(issues, &(&1["code"] == "array_kinematics"))
    refute Enum.any?(issues, &(&1["code"] == "battery_metrics"))
  end

  test "linked front and back surfaces share every power sample and independent geometry check",
       c do
    [_, thermal] = load("thermal_cooldown_planning")["resources"]["assets"]["demo-3"]

    surfaces =
      for side <- ["front", "back"],
          do: %{"array" => @id, "side" => side, "area_m2" => 0.001, "absorptivity" => 0.1}

    solar =
      get_in(c.track, configuration() ++ ["generation"])
      |> Map.take(~w(shadow_model event_search solar_radius_km))
      |> Map.merge(%{"irradiance_w_m2" => 1361, "surfaces" => surfaces})

    node = put_in(thermal, ["configuration", "solar_absorption"], solar)

    s =
      c.track
      |> update_in(@models, &(&1 ++ [node]))
      |> put_in(["resources", "sample_steps_s"], [5, 1])
      |> update_in(@modes, fn modes ->
        Map.new(modes, fn {k, v} ->
          {k, Map.merge(v, %{"thermal_heat_w" => 0, "thermal_rejection_w_k" => 0})}
        end)
      end)

    snap = PlanRevision.Reference.create!(c.mission, s)
    checked = Checker.snapshot(snap)
    assert checked["status"] == "passed", inspect(checked["issues"])
    [battery, heat] = get_in(snap["payload"]["report"], @report)

    for {power, temp} <- Enum.zip(battery["levels"], heat["levels"]) do
      assert length(power["samples"]) == length(temp["samples"])

      for {p, t} <- Enum.zip(power["samples"], temp["samples"]) do
        assert p["state"]["arrays"] === t["state"]["arrays"]
      end
    end

    invalid =
      put_in(
        s,
        @models ++ [Access.at(1), "configuration", "solar_absorption", "solar_radius_km"],
        500_000
      )

    assert_raise ArgumentError, ~r/identical deterministic solar rays/, fn ->
      Reference.run!(c.mission, invalid)
    end
  end
end
