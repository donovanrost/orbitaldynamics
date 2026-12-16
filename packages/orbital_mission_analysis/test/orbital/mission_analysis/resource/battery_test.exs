defmodule Orbital.MissionAnalysis.Resource.BatteryTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.Battery
  alias Orbital.MissionAnalysis.Path.Result

  defp config do
    %{
      "initial_wh" => 200,
      "capacity_wh" => 300,
      "reserve_wh" => 20,
      "charge_efficiency" => 0.8,
      "discharge_efficiency" => 0.9,
      "phase_load_w" => %{"hold" => 0},
      "generation" => %{"kind" => "constant", "power_w" => 0}
    }
  end

  defp prepared(c) do
    {:ok, session, _} = Battery.prepare(nil, nil, c)
    session
  end

  defp input(load),
    do: %{epoch_s: 0, phase: "hold", mode: %{"parameters" => %{"power_load_w" => load}}}

  test "sampled transfers preserve clipped prefixes at different starting charges" do
    session = prepared(put_in(config(), ["generation", "power_w"], 100))
    loads = [145, 0, 0, 0, 190, 0]

    transfer =
      Enum.reduce(Enum.with_index(loads), Battery.transfer(session, 0), fn {load, i}, acc ->
        {:ok, next} = Battery.extend_transfer(acc, input(load), i * 3600, (i + 1) * 3600, session)
        next
      end)

    phase = %{"starts_at_s" => 0, "ends_at_s" => 21600, transfers: [transfer]}

    for initial <- [70, 135, 250, 300] do
      {last, min_energy} =
        Enum.reduce(
          loads,
          {%{Battery.initial(session) | "energy_wh" => initial}, initial},
          fn load, {state, low} ->
            {:ok, next, _} = Battery.step(state, input(load), 3600, session)
            {next, min(low, next["energy_wh"])}
          end
        )

      {[row], {low, _, ending, _}} = Battery.phase_bounds(session, [phase], [], 0, initial)
      assert_in_delta ending, last["energy_wh"], 1.0e-10
      assert_in_delta low, min_energy, 1.0e-10
      refute Map.has_key?(row, :transfers)
    end
  end

  test "reserve bound discards clipped surplus before a later eclipse" do
    phase = %{
      "starts_at_s" => 0,
      "ends_at_s" => 7200,
      "load_w" => 90,
      "minimum_lit_generation_w" => 1000
    }

    session = prepared(Map.merge(config(), %{"initial_wh" => 300, "reserve_wh" => 225}))
    # The first hour charges a full pack. Only its capacity is available
    # for the second hour at 90 W / 0.9, even with abundant sunlight earlier.
    assert {200.0, 7200, 200.0, 3600.0} ==
             Battery.reserve_bound(session, [phase], [{0, 3600}], 0)

    limited =
      prepared(Map.merge(config(), %{"max_charge_bus_w" => 25, "max_discharge_bus_w" => 45}))

    # First hour stores 20 Wh; the second discharges 50 Wh at the limit.
    assert {170.0, 7200, 170.0, 3600.0} ==
             Battery.reserve_bound(limited, [phase], [{0, 3600}], 0)
  end

  test "edited phase bounds enclose sampled energy at every boundary after clipping" do
    :rand.seed(:exsss, {18, 21, 7})
    base = config() |> Map.merge(%{"max_charge_bus_w" => 80, "initial_wh" => 299})
    battery = prepared(base)
    lit = prepared(put_in(base, ["generation", "power_w"], 500))
    # Keep a fixed illumination history while editing the order and membership
    # of the loads. The first interval fills the pack on every grid.
    runs = [{0, 600}, {1000, 1600}, {2000, 2500}]

    for _ <- 1..12 do
      loads = for _ <- 1..8, do: :rand.uniform(120)

      for order <- [loads, Enum.reverse(loads), List.delete_at(loads, 3)], step <- [10, 2, 0.5] do
        phases =
          Enum.with_index([0 | order], fn load, i ->
            %{
              "starts_at_s" => i * 300,
              "ends_at_s" => (i + 1) * 300,
              "load_w" => load,
              "minimum_lit_generation_w" => if(rem(i, 3) == 1, do: 0, else: 450)
            }
          end)

        {rows, _} = Battery.phase_bounds(battery, phases, runs, 0, 299)
        assert hd(rows)["end_lower_energy_wh"] == 300

        Enum.reduce(rows, Battery.initial(battery), fn row, state ->
          assert row["start_lower_energy_wh"] <= state["energy_wh"] + 1.0e-8

          {last, minimum} =
            Enum.reduce(1..round(300 / step), {state, state["energy_wh"]}, fn i,
                                                                              {previous, low} ->
              t = row["starts_at_s"] + (i - 0.5) * step

              session =
                if Enum.any?(runs, fn {a, b} -> t >= a and t < b end), do: lit, else: battery

              {:ok, next, _} = Battery.step(previous, input(row["load_w"]), step, session)
              {next, min(low, next["energy_wh"])}
            end)

          assert row["end_lower_energy_wh"] <= last["energy_wh"] + 1.0e-8
          assert row["lower_energy_wh"] <= minimum + 1.0e-8
          last
        end)
      end
    end
  end

  test "watt-second conversion and distinct charge/discharge efficiencies are analytic" do
    c = config()
    session = prepared(c)

    assert {:ok, drained, result} =
             Battery.step(Battery.initial(session), input(90), 3600, session)

    assert_in_delta drained["energy_wh"], 100, 1.0e-12
    assert Result.status(result) == "supported"
    charging = put_in(c, ["generation", "power_w"], 200)
    assert {:ok, filled, result} = Battery.step(drained, input(0), 3600, prepared(charging))
    assert_in_delta filled["energy_wh"], 260, 1.0e-12
    assert result.metrics["battery_power_w"] == 160
  end

  test "capacity curtailment and unmet demand preserve physical storage bounds" do
    c = prepared(put_in(config(), ["generation", "power_w"], 500))
    assert {:ok, filled, _} = Battery.step(Battery.initial(c), input(0), 3600, c)
    assert filled["energy_wh"] == 300
    assert filled["curtailed_wh"] == 375
    c = prepared(%{config() | "initial_wh" => 30})
    assert {:ok, empty, result} = Battery.step(Battery.initial(c), input(90), 1800, c)
    assert empty["energy_wh"] == 0
    assert empty["unserved_wh"] == 18
    assert Result.status(result) == "violated"
    assert_in_delta result.metrics["reserve_crossing_offset_s"], 360, 1.0e-12

    assert {:ok, _, result} =
             Battery.step(%{Battery.initial(c) | "energy_wh" => 10}, input(0), 0, c)

    assert Result.status(result) == "violated"
  end

  test "piecewise sunlight and eclipse conserve energy across charge and discharge rate limits" do
    generation = %{
      "kind" => "piecewise_constant",
      "intervals" => [
        %{"starts_at_s" => 0, "ends_at_s" => 1800, "power_w" => 200},
        %{"starts_at_s" => 1800, "ends_at_s" => 5400, "power_w" => 0}
      ]
    }

    session =
      config()
      |> Map.merge(%{
        "generation" => generation,
        "max_charge_bus_w" => 60,
        "max_discharge_bus_w" => 45
      })
      |> prepared()

    {:ok, lit, _} =
      Battery.step(Battery.initial(session), %{input(100) | epoch_s: 900}, 1800, session)

    assert lit == %{"energy_wh" => 224.0, "curtailed_wh" => 20.0, "unserved_wh" => 0.0}
    {:ok, dark, result} = Battery.step(lit, %{input(100) | epoch_s: 3600}, 3600, session)
    assert dark == %{"energy_wh" => 174.0, "curtailed_wh" => 20.0, "unserved_wh" => 55.0}

    assert Enum.any?(
             result.checks,
             &(&1.id == "battery_discharge_power" and &1.margin == -55 and &1.margin_unit == "W")
           )
  end

  test "seeded intervals balance delivered bus energy and actual storage across both clips" do
    :rand.seed(:exsss, {51, 18, 20})
    c = config() |> Map.merge(%{"max_charge_bus_w" => 70, "max_discharge_bus_w" => 55})

    Enum.reduce(1..250, Battery.initial(prepared(c)), fn _, previous ->
      load = :rand.uniform(200)
      gen = :rand.uniform(200)
      hours = :rand.uniform(5)
      session = prepared(put_in(c, ["generation", "power_w"], gen))
      {:ok, state, _} = Battery.step(previous, input(load), hours * 3600, session)
      charge = min(min(max(0, gen - load), 70) * hours, (300 - previous["energy_wh"]) / 0.8)
      discharge = min(min(max(0, load - gen), 55) * hours, previous["energy_wh"] * 0.9)
      unmet = state["unserved_wh"] - previous["unserved_wh"]
      curtailed = state["curtailed_wh"] - previous["curtailed_wh"]
      assert_in_delta gen * hours + discharge + unmet, load * hours + charge + curtailed, 1.0e-10

      assert_in_delta state["energy_wh"] - previous["energy_wh"],
                      0.8 * charge - discharge / 0.9,
                      1.0e-10

      state
    end)
  end

  test "zero bus ratings prohibit transfer and explicit unknown ratings propagate" do
    for name <- ~w(max_charge_bus_w max_discharge_bus_w) do
      s = prepared(Map.put(config(), name, :null))
      assert {:ok, _, result} = Battery.step(Battery.initial(s), input(10), 1, s)
      assert Result.status(result) == "unknown"
    end

    s = prepared(Map.put(config(), "max_discharge_bus_w", 0))
    assert {:ok, state, _} = Battery.step(Battery.initial(s), input(10), 3600, s)
    assert state["unserved_wh"] == 10 and state["energy_wh"] == 200
  end

  test "missing inputs are unknown and malformed charging declarations are rejected" do
    for c <- [
          config() |> put_in(["generation", "power_w"], :null),
          config() |> put_in(["phase_load_w"], %{})
        ] do
      session = prepared(c)
      assert {:ok, _, result} = Battery.step(Battery.initial(session), input(90), 10, session)
      assert Result.status(result) == "unknown"
    end

    assert_raise ArgumentError, fn ->
      Battery.prepare(nil, nil, %{config() | "charge_efficiency" => 0})
    end

    bad = %{
      config()
      | "generation" => %{
          "kind" => "piecewise_constant",
          "intervals" => [
            %{"starts_at_s" => 0, "ends_at_s" => 10, "power_w" => 5},
            %{"starts_at_s" => 9, "ends_at_s" => 20, "power_w" => 5}
          ]
        }
    }

    assert_raise ArgumentError, fn -> Battery.prepare(nil, nil, bad) end
  end
end
