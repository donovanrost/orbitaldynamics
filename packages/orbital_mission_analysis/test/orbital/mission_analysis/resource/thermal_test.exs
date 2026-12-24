defmodule Orbital.MissionAnalysis.Resource.ThermalTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.Thermal
  alias Orbital.MissionAnalysis.Path.Result

  defp config,
    do: %{
      "initial_temperature_k" => 300,
      "heat_capacity_j_k" => 100,
      "sink_temperature_k" => 290,
      "conductance_w_k" => 1,
      "minimum_temperature_k" => 280,
      "maximum_temperature_k" => 320,
      "phase_heat_w" => %{"hold" => 0}
    }

  defp input(q, extra \\ 0),
    do: %{
      phase: "hold",
      mode: %{"parameters" => %{"thermal_heat_w" => q, "thermal_rejection_w_k" => extra}}
    }

  defp session(c), do: elem(Thermal.prepare(nil, nil, c), 1)

  test "adiabatic heating, exponential cooling and heat equilibrium have known answers" do
    c = Map.put(config(), "conductance_w_k", 0)
    s = session(c)
    {:ok, next, r} = Thermal.step(Thermal.initial(s), input(20), 50, s)
    assert_in_delta next["temperature_k"], 310, 1.0e-12
    assert Result.status(r) == "supported"
    s = session(config())
    {:ok, next, _} = Thermal.step(Thermal.initial(s), input(0), 100, s)
    assert_in_delta next["temperature_k"], 290 + 10 / :math.exp(1), 1.0e-12
    {:ok, next, _} = Thermal.step(Thermal.initial(s), input(10), 100, s)
    assert_in_delta next["temperature_k"], 300, 1.0e-12
  end

  test "constant-interval partitioning preserves temperature and energy balance" do
    s = session(config())
    initial = Thermal.initial(s)
    {:ok, whole, r} = Thermal.step(initial, input(20), 80, s)

    split =
      Enum.reduce(1..80, initial, fn _, state ->
        {:ok, next, _} = Thermal.step(state, input(20), 1, s)
        next
      end)

    assert_in_delta whole["temperature_k"], split["temperature_k"], 1.0e-11

    assert_in_delta r.metrics["stored_heat_change_j"] + r.metrics["integrated_rejected_heat_j"],
                    r.metrics["integrated_heat_input_j"],
                    1.0e-10

    weak = session(Map.put(config(), "conductance_w_k", 1.0e-14))
    {:ok, next, _} = Thermal.step(initial, input(10), 1, weak)
    assert_in_delta next["temperature_k"], 300.1, 1.0e-11
  end

  test "hot/cold violations include the initial point, and cooldown increases heat rejection" do
    s = session(config())
    initial = Thermal.initial(s)
    {:ok, _, r} = Thermal.step(initial, input(100), 100, s)
    assert Result.status(r) == "violated"
    {:ok, warm, _} = Thermal.step(initial, input(0), 20, s)
    {:ok, cool, _} = Thermal.step(initial, input(0, 4), 20, s)
    assert cool["temperature_k"] < warm["temperature_k"]
    {:ok, _, r} = Thermal.step(%{"temperature_k" => 279}, input(100), 20, s)
    assert Result.status(r) == "violated"
  end

  test "unknown heat/state stays unknown and invalid parameters fail closed" do
    s = session(config())
    {:ok, _, r} = Thermal.step(Thermal.initial(s), input(:null), 1, s)
    assert Result.status(r) == "unknown"
    {:ok, _, r} = Thermal.step(%{"temperature_k" => :null}, input(0), 1, s)
    assert Result.status(r) == "unknown"
    assert_raise ArgumentError, fn -> session(Map.put(config(), "heat_capacity_j_k", 0)) end
    assert_raise ArgumentError, fn -> session(Map.put(config(), "minimum_temperature_k", 400)) end
  end

  test "a rotating surface sees projected sunlight and the central body's shadow" do
    alias Orbital.Astro.{Environment.FixedEnvironment, SphericalScene}
    alias Orbital.Foundation.{CentralBody, Epoch, Frame, Pointing, Quaternion, StateVector}
    alias Orbital.Attitude.Profile
    frame = Frame.earth_inertial_j2000()
    epoch = Epoch.new!(0, :utc)

    env =
      FixedEnvironment.new!(frame, epoch,
        sun_direction: {1, 0, 0},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0,
        starts_at_s: -1,
        ends_at_s: 11
      )

    scene = SphericalScene.new!(CentralBody.earth(), frame, :utc, {FixedEnvironment, env})
    surface = %{"area_m2" => 2, "normal_body" => [1, 0, 0], "absorptivity" => 0.25}

    solar = %{
      "irradiance_w_m2" => 100,
      "shadow_model" => "cylindrical_point_sun",
      "event_search" => %{
        "max_check_step_s" => 10,
        "time_tolerance_s" => 0.001,
        "max_iterations" => 48,
        "max_evaluations" => 10000
      },
      "surfaces" => [surface]
    }

    c = Map.put(config(), "solar_absorption", solar)
    {:ok, s, _} = Thermal.prepare(nil, scene, c)
    w = {0, 0, 9}

    p =
      Profile.new!(frame, :utc, [
        Profile.sampled([{0, {1, 0, 0, 0}, w}, {10, Quaternion.increment({0, 0, 90}), w}])
      ])

    for {t, x, expected} <- [
          {0, 7000, 50},
          {5, 7000, 50 / :math.sqrt(2)},
          {10, 7000, 0},
          {0, -7000, 0}
        ] do
      {:ok, k} = Profile.evaluate(p, %{}, t)
      state = StateVector.new!({x, 0, 0}, {0, 7, 0}, Epoch.new!(t, :utc), frame)

      i =
        Map.merge(input(0), %{
          spacecraft_state: state,
          pointing: Pointing.new!(frame, k.quaternion)
        })

      {:ok, scalar, r} = Thermal.step(Thermal.initial(s), i, 1, s)
      alias Orbital.MissionAnalysis.Resource.ThermalNetwork

      config = %{
        "nodes" => [
          %{
            "id" => "bus",
            "heat_capacity_j_k" => 100,
            "initial_temperature_k" => 300,
            "sink" => %{"temperature_k" => 290, "conductance_w_k" => 1},
            "survival" => [280, 320],
            "operating" => [280, 320]
          }
        ],
        "couplings" => [],
        "heaters" => [],
        "phase_heat_w" => %{"hold" => %{}},
        "absolute_tolerance_k" => 0.001,
        "max_substeps_per_interval" => 8,
        "environment" =>
          Map.merge(Map.delete(solar, "surfaces"), %{
            "albedo" => 0,
            "olr_w_m2" => 0,
            "space_temperature_k" => 3
          }),
        "surfaces" => [Map.merge(surface, %{"node" => "bus", "emissivity" => 0})]
      }

      {:ok, network, _} = ThermalNetwork.prepare(nil, scene, config)

      input =
        put_in(i, [:mode, "parameters"], %{
          "network_heat_w" => %{},
          "network_rejection_w_k" => %{},
          "network_operating" => []
        })

      {:ok, y, result} = ThermalNetwork.step(ThermalNetwork.initial(network), input, 1, network)
      assert y["temperature_k"]["bus"] === scalar["temperature_k"]

      for key <- ~w(stored_heat_change_j integrated_heat_input_j integrated_rejected_heat_j),
          do: assert(result.metrics[key] === r.metrics[key])

      checks = fn row -> Enum.map(row.checks, &{&1.status, &1.margin}) end
      assert checks.(r) === checks.(result)
      assert_in_delta r.metrics["absorbed_solar_w"], expected, 1.0e-10
    end

    {:ok, _, r} = Thermal.step(Thermal.initial(s), input(0), 1, s)
    assert Result.status(r) == "unknown"
  end
end
