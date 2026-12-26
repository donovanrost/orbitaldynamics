defmodule Orbital.Bench.PlanValidation.ElectricalArrayTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray.Electrical
  alias Electrical.Curve

  alias Orbital.MissionReference.{
    ReferenceMission,
    Attitude.Reference,
    Design.SolarCell,
    Design.Replay
  }

  alias Orbital.MissionVerification.PlanValidation.Battery

  defp load(name),
    do:
      ReferenceMission.load!(
        Application.app_dir(:orbital_mission_reference, "priv/studies/#{name}.json")
      )

  defp record,
    do:
      Application.app_dir(:orbital_components, "priv/examples/solar_cell.json")
      |> File.read!()
      |> :json.decode()

  @channel %{
    "id" => "bus",
    "kind" => "mppt",
    "min_v" => 0,
    "max_v" => 80,
    "tracking_efficiency" => 0.99,
    "conversion_efficiency" => 0.9
  }
  @det %{"id" => "bus", "kind" => "det_bus", "bus_v" => 29.887, "conversion_efficiency" => 0.9}
  @string %{
    "channel" => "bus",
    "cells_per_group" => 1,
    "count" => 1,
    "harness_ohm" => 0,
    "blocking_v" => 0,
    "bypass_v" => 0.5,
    "mask" => [1],
    "temperature_k" => 301
  }
  @panel %{
    "id" => "synthetic-array",
    "area_m2" => 2.4,
    "normal_body" => [1, 0, 0],
    "strings" => [@string]
  }
  @design %{"channels" => [@channel], "panels" => [@panel]}
  @light %{"shadow_model" => "cylindrical_point_sun", "solar_irradiance_w_m2" => 1361}

  test "the conditioned record predicts its synthetic IV, short circuit and maximum power points" do
    assert [] == Orbital.Components.FidelityDeclaration.issues(SolarCell.fidelity_declaration())
    config = SolarCell.configuration!(record(), @design, @light)
    {array, _} = Electrical.prepare(config["electrical"], config["panels"])
    s = Curve.string(hd(hd(array.channels).strings), 1361)
    facts = record()["facts"]

    for [v, i] <- facts["iv_curve"]["points"] do
      assert_in_delta Curve.current([s], v), i, 1.0e-9
    end

    assert_in_delta Curve.current([s], 0), facts["isc_a"]["value"], 1.0e-9
    assert_in_delta elem(Curve.voltage(s, 0), 0), facts["voc_v"]["value"], 1.0e-9
    {v, i} = Curve.mpp([s], 0, 80)
    assert_in_delta v, facts["vmp_v"]["value"], 1.0e-7
    assert_in_delta i, facts["imp_a"]["value"], 1.0e-7

    aged =
      SolarCell.configuration!(record(), @design, Map.put(@light, "fluence_1mev_e_cm2", 1.0e15))

    assert aged["electrical"]["radiation"]["voc_remaining"] == 0.93
    bad = put_in(record(), ~w(facts a_v conditions temperature value), 300)
    assert_raise ArgumentError, fn -> SolarCell.configuration!(bad, @design, @light) end

    assert_raise ArgumentError, fn ->
      SolarCell.configuration!(record(), @design, Map.put(@light, "fluence_1mev_e_cm2", 500))
    end
  end

  test "reduced handoffs and independent rated replay decline electrical arrays" do
    config = SolarCell.configuration!(record(), @design, @light)
    refute Battery.known?(config)

    for row <- [
          %{"configuration" => %{"generation" => config}},
          %{
            "assumptions" => %{
              "battery" => %{"generation_assumptions" => %{"configuration" => config}}
            }
          }
        ] do
      assert_raise ArgumentError, ~r/electrical arrays/, fn ->
        Replay.require_energy_state!(row)
      end
    end
  end

  test "the independent regulated circuit checker declines a direct battery bus" do
    channel = %{"kind" => "battery_bus", "id" => "bus"}
    g = SolarCell.configuration!(record(), %{@design | "channels" => [channel]}, @light)
    c = %{"storage" => "equivalent_circuit", "generation" => g}

    assert {[%{"severity" => "unsupported", "code" => "battery_model_unsupported"}], %{}} =
             Battery.verify(c, [], %{}, [], "battery")
  end

  test "a cold wing clears the reserve with tracking and misses it at the hot end-of-life bus voltage" do
    mission = load("reference_energy")
    base = put_in(load("illumination_solar"), ["resources", "sample_steps_s"], [2])
    path = ["resources", "assets", "demo-1", Access.at(0), "configuration"]
    cfg = get_in(base, path)
    env = Map.drop(cfg["generation"], ~w(kind panels bus_efficiency))

    s = %{
      @string
      | "count" => 48,
        "cells_per_group" => 8,
        "mask" => [1, 1],
        "temperature_k" => 235,
        "harness_ohm" => 0.08,
        "blocking_v" => 0.35
    }

    panel = %{@panel | "strings" => [s]}

    counts =
      for ch <- [@channel, @det] do
        g = SolarCell.configuration!(record(), %{"panels" => [panel], "channels" => [ch]}, env)
        study = put_in(base, path, Map.merge(cfg, %{"generation" => g, "reserve_wh" => 22.75}))
        length(Reference.run!(mission, study)["activities"])
      end

    assert counts == [1, 0]
  end

  test "an installed opaque cover reverses the cold wing booking" do
    mission = load("reference_energy")
    base = put_in(load("illumination_solar"), ["resources", "sample_steps_s"], [2])
    path = ["resources", "assets", "demo-1", Access.at(0), "configuration"]
    cfg = get_in(base, path)
    env = Map.drop(cfg["generation"], ~w(kind panels bus_efficiency))

    env =
      Map.put_new(env, "event_search", %{
        "max_check_step_s" => 2,
        "time_tolerance_s" => 0.001,
        "max_iterations" => 64,
        "max_evaluations" => 100_000
      })

    s =
      Map.merge(@string, %{
        "count" => 48,
        "cells_per_group" => 8,
        "mask" => [1, 1],
        "temperature_k" => 235,
        "harness_ohm" => 0.08,
        "blocking_v" => 0.35,
        "groups_m" => [[-0.4, -1.2, 0, -1.15], [0, -1.2, 0.4, -1.15]],
        "copy_pitch_m" => [0, 0.05],
        "cell_grid" => [8, 1]
      })

    panel =
      Map.merge(@panel, %{
        "strings" => [s],
        "origin_body_m" => [0, 0, 0],
        "in_plane_body" => [0, 1, 0],
        "outline_m" => [-0.4, -1.2, 0.4, 1.2]
      })

    cover = %{
      "id" => "cover",
      "shape" => "plate",
      "frame" => panel["id"],
      "center_m" => [0, 0, 0.001],
      "size_m" => [0.9, 2.5],
      "axes" => [[1, 0, 0], [0, 1, 0]]
    }

    counts =
      for structure <- [[], [cover]] do
        design = %{
          "panels" => [panel],
          "channels" => [@channel],
          "group_illumination" => "minimum_cell",
          "structure" => structure
        }

        g = SolarCell.configuration!(record(), design, env)
        study = put_in(base, path, Map.merge(cfg, %{"generation" => g, "reserve_wh" => 22.75}))
        report = Reference.run!(mission, study)
        length(report["activities"])
      end

    assert counts == [1, 0]
  end
end
