defmodule Orbital.MissionAnalysis.Resource.CircuitTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.{Battery, ThermalNetwork}
  alias Battery.Circuit
  alias Orbital.MissionAnalysis.Path.Result

  import Orbital.MissionAnalysis.CircuitFixture, only: [config: 0]

  test "only loads above the initial discharge capability request early assessment" do
    modes = fn load -> %{"work" => %{"power_load_w" => load}} end
    {:ok, s, _} = Battery.prepare(nil, nil, config())
    assert Battery.screen_order(s, modes.(3.5)) == :after_paths
    assert Battery.screen_order(s, modes.(3.501)) == :append
    assert Battery.screen_order(s, modes.(:null)) == :after_paths
    assert Battery.screen_order(s, %{}) == :after_paths
    assert Battery.screen_order(put_in(s.circuit.temperature, 262), modes.(10)) == :after_paths

    for {parallel, expected} <- [{4, :append}, {6, :after_paths}] do
      c =
        Map.merge(config(), %{
          "series" => 7,
          "parallel" => parallel,
          "phase_load_w" => %{"brake" => 30}
        })

      {:ok, session, _} = Battery.prepare(nil, nil, c)
      assert Battery.screen_order(session, modes.(80)) == expected
    end
  end

  defp rc(c),
    do:
      put_in(c, ["cell", "rc"], %{"capacitance_f" => 600, "resistance_ohm" => [0.1, 0.05, 0.05]})

  defp run(c, p, dt),
    do: Circuit.step(Circuit.initial(c), Circuit.prepare(c), c["temperature_k"], p, dt)

  test "CC to cutoff and usable Ah depend on rate and temperature" do
    for {amps, temp, r} <- [{0.2, 298, 0.1}, {1, 298, 0.1}, {1, 263, 0.3}] do
      c = config() |> put_in(["cell", "discharge_a"], amps) |> Map.put("temperature_k", temp)
      time = (0.6 - amps * r) * 3600 / amps
      {:ok, s, result} = run(c, -10, time)
      assert_in_delta s["throughput_ah"], 0.6 - amps * r, 1.0e-10
      assert_in_delta result.metrics["terminal_v"], 3, 1.0e-10
      assert Result.status(result) == "violated"
      assert s["unserved_wh"] > 0
    end
  end

  test "CC then exponential CV, full bus surplus accounting" do
    {:ok, s, r} = run(config(), 10, 1080 + 360)
    assert_in_delta s["soc"], 1 - 0.1 / :math.exp(1), 1.0e-10
    assert_in_delta r.metrics["current_a"], -1 / :math.exp(1), 1.0e-10
    assert_in_delta r.metrics["terminal_v"], 4, 1.0e-10
    assert_in_delta s["curtailed_wh"], 4 - 0.3 * 3.85 - 0.4 * (1 - 1 / :math.exp(1)), 1.0e-9
    assert Result.status(r) == "supported"
  end

  test "polarization step and capacitor energy close against terminal work" do
    {:ok, s, _} = run(rc(config()), -10, 30)
    v = 0.05 * (1 - 1 / :math.exp(1))
    assert_in_delta s["polarization_v"], v, 1.0e-12
    chemical = 30 * (3.6 - 15 / 3600)
    terminal = chemical - 3 - 0.05 * (30 - 30 * (1 - 1 / :math.exp(1)))
    assert_in_delta chemical, terminal + s["heat_j"] + 300 * v * v, 1.0e-11
  end

  test "inhibited charge, domain, and cold discharge" do
    c = Map.put(config(), "temperature_k", 263)
    {:ok, s, r} = run(c, 10, 360)
    assert s["curtailed_wh"] == 1
    assert Result.status(r) == "supported"
    assert Result.status(elem(run(Map.put(c, "temperature_k", 262), 10, 1), 2)) == "unknown"

    for {k, status} <- [{298, "supported"}, {263, "violated"}] do
      c = Map.merge(c, %{"temperature_k" => k, "initial_soc" => 0.2})
      assert Result.status(elem(run(c, -2.5, 10), 2)) == status
    end
  end

  defp network do
    %{
      "nodes" => [
        %{
          "id" => "pack",
          "initial_temperature_k" => 298,
          "heat_capacity_j_k" => 100,
          "survival" => [200, 400],
          "operating" => [250, 350]
        }
      ],
      "heaters" => [],
      "couplings" => [],
      "surfaces" => [],
      "phase_heat_w" => %{"activity" => %{}},
      "battery_node" => "pack",
      "battery_resource_id" => "b",
      "absolute_tolerance_k" => 0.001,
      "max_substeps_per_interval" => 100
    }
  end

  test "prepared order reads the initial pack node without changing the replay session" do
    alias Orbital.MissionAnalysis.Resource.{Policy, Runner}

    modes = %{
      "work" => %{
        "power_load_w" => 3.4,
        "network_heat_w" => %{},
        "network_rejection_w_k" => %{},
        "network_operating" => []
      }
    }

    path = %{assets: %{"asset" => %{modes: modes}}}

    for {temp, expected} <- [{263, :append}, {298, :after_paths}] do
      c = Map.delete(config(), "temperature_k")
      cfg = put_in(network(), ["nodes", Access.at(0), "initial_temperature_k"], temp)

      models =
        for {id, module, configuration} <- [{"b", Battery, c}, {"t", ThermalNetwork, cfg}],
            do: %{id: id, module: module, configuration: configuration, exclusive_cost_keys: []}

      policy =
        Policy.new!(%{"asset" => models},
          sample_steps_s: [1],
          max_intervals_per_asset: 100,
          max_evaluations: 1000
        )

      prepared = Runner.prepare(policy, %{"asset" => nil}, %{}, %{}, nil, path)
      [battery, thermal] = prepared.prepared["asset"]
      assert battery.screen_order == expected
      assert thermal.screen_order == :first_booking
      {:ok, original, _} = Battery.prepare(nil, nil, c)
      assert battery.session === original
    end
  end

  test "heat enters an insulated node once and uses its initial temperature" do
    c = Map.delete(rc(config()), "temperature_k")
    {:ok, b, _} = Battery.prepare(nil, nil, c)

    cfg = network()
    {:ok, t, _} = ThermalNetwork.prepare(nil, nil, cfg)

    models =
      for {id, module, s} <- [{"b", Battery, b}, {"t", ThermalNetwork, t}],
          do: %{
            id: id,
            module: module,
            session: s,
            initial: module.initial(s),
            assumptions: %{},
            boundary_status: :complete
          }

    ThermalNetwork.validate_pairs!(models)
    [m] = ThermalNetwork.pair(models)

    input = %{
      phase: "activity",
      mode: %{
        "name" => "work",
        "parameters" => %{
          "power_load_w" => 10,
          "network_heat_w" => %{},
          "network_rejection_w_k" => %{},
          "network_operating" => []
        }
      }
    }

    {:ok, x, r} = ThermalNetwork.step(m.initial, input, 30, m.session)
    assert r.metrics["battery"]["cell_temperature_k"] == 298
    assert_in_delta (x["temperature_k"]["pack"] - 298) * 100, x["heat_j"], 1.0e-9
    assert x["heat_j"] > 3
  end

  test "energy transfers and all reserve certificates decline" do
    {:ok, s, _} = Battery.prepare(nil, nil, config())
    assert Battery.transfer(s, 0) == :unknown
    assert Battery.extend_transfer(nil, nil, 0, 1, s) == :unknown
    assert Battery.phase_bounds(s, [], [], 0, 1) == :unknown
    assert Battery.reserve_bound(s, [], [], 0) == :unknown

    for initial <- [Battery.initial(s), Map.put(Battery.initial(s), "arrays", %{})] do
      model = %{session: s, initial: initial, strategy: %{battery: %{}}}

      assert Orbital.MissionAnalysis.Screening.reserve_certificate(
               model,
               nil,
               [],
               [],
               nil,
               nil,
               %{}
             ) == nil

      assert [^model] =
               Orbital.MissionAnalysis.Resource.TerminalBound.prepare(
                 [model],
                 nil,
                 [],
                 nil,
                 nil,
                 %{idle_battery_source: {nil, nil}},
                 true
               )
    end
  end

  test "a power knee below the voltage ceiling limits supply, and temperature can inhibit it" do
    c = config() |> put_in(["cell", "min_v"], 1) |> put_in(["cell", "discharge_a"], 100)
    {:ok, _, r} = run(c, -40, 1)
    check = List.last(r.checks)
    assert check.details == %{"reason" => "peak", "crossing_offset_s" => 0.0}
    assert check.margin < 0
    c = put_in(c, ["cell", "discharge_window_k"], [300, 320])
    {:ok, s, r} = run(c, -10, 36)
    assert s["soc"] == 0.6
    assert_in_delta s["unserved_wh"], 0.1, 1.0e-12

    assert Enum.any?(
             r.checks,
             &(&1.id == "battery_discharge_temperature" and &1.status == :violated)
           )
  end

  test "pack scaling, entropic cooling and work-limit refusal" do
    c = config() |> put_in(["cell", "entropy_v_k"], [0.001, 0.001])
    {:ok, a, _} = run(c, -1, 30)
    {:ok, b, r} = run(Map.merge(c, %{"series" => 3, "parallel" => 2}), -6, 30)
    assert a["heat_j"] < 0
    assert_in_delta b["heat_j"], 6 * a["heat_j"], 1.0e-12
    assert_in_delta b["throughput_ah"], 2 * a["throughput_ah"], 1.0e-12
    assert a["soc"] == b["soc"]
    assert_in_delta r.metrics["current_a"] * r.metrics["terminal_v"], 6, 1.0e-12

    stiff =
      rc(c) |> Map.put("initial_soc", 0.05) |> put_in(["cell", "rc", "capacitance_f"], 0.001)

    {:ok, x, result} = run(stiff, -10, 30)
    assert Result.status(result) == "unknown"
    assert x == Circuit.initial(stiff)
  end

  test "first cut-off inside a previously supported interval" do
    c = Map.put(config(), "initial_soc", 0.101)
    {:ok, _, r} = run(c, -2.99, 12)
    check = List.last(r.checks)
    assert check.details["reason"] == "cutoff"
    assert_in_delta check.details["crossing_offset_s"], 4.82, 0.05
    assert Result.status(r) == "violated"
  end
end
