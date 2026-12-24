defmodule Orbital.MissionAnalysis.Resource.ThermalNetworkTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.{Battery, Thermal, ThermalNetwork}
  alias Orbital.MissionAnalysis.Resource.ThermalNetwork.Solver
  alias Orbital.MissionAnalysis.Path.Result

  defp node(id, t),
    do: %{
      "id" => id,
      "initial_temperature_k" => t,
      "heat_capacity_j_k" => 100,
      "survival" => [150, 500],
      "operating" => [200, 310]
    }

  defp config(nodes, edges),
    do: %{
      "nodes" => nodes,
      "couplings" => edges,
      "surfaces" => [],
      "heaters" => [],
      "absolute_tolerance_k" => 0.00001,
      "max_substeps_per_interval" => 1024,
      "phase_heat_w" => %{"hold" => %{}}
    }

  defp edge(g),
    do: %{"from" => "bus", "to" => "payload", "conductance_w_k" => g, "exchange_area_m2" => 0}

  defp session(c), do: elem(ThermalNetwork.prepare(nil, nil, c), 1)

  defp input(active, heat),
    do: %{
      epoch_s: 0.0,
      interval_start_s: 0.0,
      phase: "hold",
      mode: %{
        "name" => "work",
        "parameters" => %{
          "network_heat_w" => heat,
          "network_rejection_w_k" => %{},
          "network_operating" => active,
          "power_load_w" => 0.0
        }
      }
    }

  defp run(s, i, h), do: ThermalNetwork.step(ThermalNetwork.initial(s), i, h, s)

  test "linear singleton reproduces cooldown, weak rejection and insulated heat exactly" do
    for {k, rejection, watts, h} <- [
          {0.1, 5, 0, 20},
          {0.1, 0, 100, 10},
          {1.0e-14, 0, 5, 1},
          {0, 0, 20, 90}
        ] do
      c = %{
        "initial_temperature_k" => 304,
        "heat_capacity_j_k" => 100,
        "sink_temperature_k" => 290,
        "conductance_w_k" => k,
        "minimum_temperature_k" => 280,
        "maximum_temperature_k" => 310,
        "phase_heat_w" => %{"hold" => 0}
      }

      {:ok, s, _} = Thermal.prepare(nil, nil, c)

      i = %{
        phase: "hold",
        mode: %{
          "parameters" => %{"thermal_heat_w" => watts, "thermal_rejection_w_k" => rejection}
        }
      }

      {:ok, x, scalar} = Thermal.step(Thermal.initial(s), i, h, s)

      n =
        Map.merge(node("bus", 304), %{
          "survival" => [280, 310],
          "operating" => [280, 310],
          "sink" => %{"temperature_k" => 290, "conductance_w_k" => k}
        })

      i =
        put_in(input([], %{"bus" => watts}), [:mode, "parameters", "network_rejection_w_k"], %{
          "bus" => rejection
        })

      {:ok, y, network} = run(session(config([n], [])), i, h)
      assert x["temperature_k"] === y["temperature_k"]["bus"]

      for key <- ~w(stored_heat_change_j integrated_heat_input_j integrated_rejected_heat_j),
          do: assert(scalar.metrics[key] === network.metrics[key])

      values = fn r -> Enum.map(r.checks, &{&1.margin, &1.status}) end
      assert values.(network) === values.(scalar)
    end
  end

  test "invalid topology and missing mode inputs fail closed" do
    [bus, payload] = nodes = [node("bus", 300), node("payload", 300)]

    for bad <- [
          config([bus, bus], []),
          config([payload], [edge(1)]),
          config(nodes, [edge(1), edge(2)]),
          config(nodes, [edge(-1)]),
          config([Map.put(bus, "operating", [100, 400])], [])
        ] do
      assert_raise ArgumentError, fn -> session(bad) end
    end

    s = session(config(nodes, [edge(1)]))
    {:ok, _, result} = run(s, put_in(input([], %{}), [:mode, "parameters"], %{}), 10)
    assert Result.status(result) == "unknown"
    assert_raise ArgumentError, fn -> run(s, input(["uninstalled"], %{}), 10) end

    assert ThermalNetwork.exchange(ThermalNetwork.initial(s), "bus", fn _ -> -1 end) == %{
             "bus" => -1.0
           }
  end

  test "two-node conduction step conserves heat and follows the difference mode" do
    s = session(config([node("bus", 300), node("payload", 300)], [edge(2)]))
    {:ok, x, r} = run(s, input([], %{"bus" => 40}), 100)
    offset = 5 * (1 - :math.exp(-4))
    assert_in_delta x["temperature_k"]["bus"], 320 + offset, 0.01
    assert_in_delta x["temperature_k"]["payload"], 320 - offset, 0.01
    assert abs(r.metrics["energy_residual_j"]) < 4.001e-6
    assert r.metrics["solver_retries"] > 0
    {:ok, _, r} = run(%{s | budget: 1}, input([], %{"bus" => 40}), 100)
    assert Result.status(r) == "unknown"
  end

  test "safe endpoints can hide a payload excursion" do
    bus = Map.put(node("bus", 400), "sink", %{"temperature_k" => 280, "conductance_w_k" => 1})
    s = session(config([bus, node("payload", 280)], [edge(2)]))
    {:ok, x, r} = run(s, input(["payload"], %{}), 1000)
    assert Result.status(r) == "violated"
    assert x["temperature_k"]["payload"] < 310
    h = x["thermal_history"]["payload"]
    assert h["max_k"] > 310
    hot = h["limits"]["thermal_payload_operating_hot"]
    assert hot["first_crossing_s"] > 0 and hot["outside_s"] > 0
    {:ok, _, r} = run(s, input([], %{}), 1000)
    assert Result.status(r) == "supported"
  end

  test "lumping accepts a pulse that overheats an operating payload" do
    s = session(config([node("bus", 300), node("payload", 300)], [edge(0.1)]))
    {:ok, x, r} = run(s, input(["payload"], %{"payload" => 150}), 10)
    assert Result.status(r) == "violated"
    assert x["limiting_node"] == "payload"

    {:ok, l, _} =
      Thermal.prepare(nil, nil, %{
        "initial_temperature_k" => 300,
        "heat_capacity_j_k" => 200,
        "minimum_temperature_k" => 200,
        "maximum_temperature_k" => 310,
        "phase_heat_w" => %{"hold" => 0},
        "sink_temperature_k" => 290,
        "conductance_w_k" => 0
      })

    {:ok, _, r} =
      Thermal.step(
        Thermal.initial(l),
        %{
          phase: "hold",
          mode: %{"parameters" => %{"thermal_heat_w" => 150, "thermal_rejection_w_k" => 0}}
        },
        10,
        l
      )

    assert Result.status(r) == "supported"
  end

  test "sampled latch draws through the battery and preserves the deadband" do
    c = config([node("pack", 280)], [])

    h = %{
      "id" => "strip",
      "node" => "pack",
      "on_k" => 280,
      "off_k" => 285,
      "initially_on" => false,
      "power_w" => 10
    }

    s = session(%{c | "heaters" => [h]} |> Map.put("battery_resource_id", "power"))

    {:ok, b, a} =
      Battery.prepare(nil, nil, %{
        "initial_wh" => 2,
        "capacity_wh" => 5,
        "reserve_wh" => 1.95,
        "charge_efficiency" => 1,
        "discharge_efficiency" => 1,
        "phase_load_w" => %{"hold" => 0},
        "generation" => %{"kind" => "constant", "power_w" => 0}
      })

    battery = %{
      module: Battery,
      session: b,
      initial: Battery.initial(b),
      assumptions: a,
      id: "power",
      boundary_status: :complete
    }

    network = %{
      module: ThermalNetwork,
      session: s,
      initial: ThermalNetwork.initial(s),
      assumptions: %{},
      id: "net",
      boundary_status: :complete
    }

    assert_raise ArgumentError, fn -> ThermalNetwork.validate_pairs!([network]) end

    assert_raise ArgumentError, fn ->
      ThermalNetwork.validate_pairs!([network, network, battery])
    end

    [pair] = ThermalNetwork.pair([network, battery])
    i = input([], %{})
    {:ok, _, r} = Battery.step(battery.initial, i, 20, b)
    assert Result.status(r) == "supported"
    {:ok, x, _} = run(pair.session, i, 0)
    refute x["heaters"]["strip"]
    {:ok, x, r} = ThermalNetwork.step(x, i, 20, pair.session)
    assert Result.status(r) == "violated"
    assert x["heater_energy_j"] == 200
    assert ThermalNetwork.exchange(x, "pack", fn t -> t - 280 end) == %{"pack" => 2.0}
    {:ok, x, _} = ThermalNetwork.step(x, i, 30, pair.session)
    assert x["heaters"]["strip"]
    {:ok, x, _} = ThermalNetwork.step(x, i, 1, pair.session)
    refute x["heaters"]["strip"]
  end

  test "radiator approaches equilibrium from either side" do
    r = 5.670374419e-8 * 0.8

    for t <- [260.0, 350.0] do
      {:ok, [y], _, _, _} =
        Solver.solve([{100.0, r * :math.pow(300, 4), 0.0, 0.0, r}], [], [t], 2000.0, 1.0e-6, 4096)

      assert_in_delta y, 300.0, 1.0e-6
    end
  end

  test "sinusoidal transfer function of a sampled linear node" do
    n = 360
    w = 2 * :math.pi() / n
    a = :math.exp(-0.01)

    {_, samples} =
      Enum.reduce(0..(12 * n - 1), {290.0, []}, fn i, {t, ys} ->
        {:ok, [y], _, _, _} =
          Solver.solve(
            [{100.0, 10 + 5 * :math.cos(w * i), 1.0, 280.0, 0.0}],
            [],
            [t],
            1,
            1.0e-6,
            1
          )

        {y, if(i >= 11 * n, do: [{t - 290, w * i} | ys], else: ys)}
      end)

    re = 2 * Enum.sum_by(samples, fn {y, p} -> y * :math.cos(p) end) / n / 5
    im = 2 * Enum.sum_by(samples, fn {y, p} -> y * :math.sin(p) end) / n / 5
    gain = :math.sqrt(re * re + im * im)
    lag = :math.atan2(im, re)
    assert_in_delta gain, (1 - a) / :math.sqrt(1 + a * a - 2 * a * :math.cos(w)), 1.0e-9
    assert_in_delta lag, :math.atan2(:math.sin(w), :math.cos(w) - a), 1.0e-9
    assert_in_delta gain, 1 / :math.sqrt(1 + 10000 * w * w), w
    assert_in_delta lag, :math.atan(100 * w), w
  end

  test "projected spherical cap agrees with independent ring integration" do
    for k <- [0.3, 0.93], u <- [-1.0, -k, -0.2, 0.0, 0.1, k, 1.0] do
      # Integrate positive incidence over azimuth analytically, then Simpson in polar angle.
      n = 65536
      h = :math.asin(k) / n

      area =
        Enum.sum_by(0..n, fn j ->
          a = u * :math.cos(j * h)
          b = :math.sqrt(1 - u * u) * :math.sin(j * h)

          phi =
            cond do
              a >= b -> :math.pi()
              a <= -b -> 0.0
              true -> :math.acos(-a / b)
            end

          weight =
            cond do
              j in [0, n] -> 1
              rem(j, 2) == 0 -> 2
              true -> 4
            end

          weight * 2 * (a * phi + b * :math.sin(phi)) * :math.sin(j * h)
        end) * h / 3 / :math.pi()

      assert_in_delta ThermalNetwork.view_factor(k, u), area, 1.0e-9
    end
  end
end
