defmodule Orbital.Bench.PlanValidation.CircuitTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.Battery.Circuit
  alias Orbital.MissionReference.{ReferenceMission, Attitude.Reference, Design.Cell, PlanRevision}
  alias Orbital.MissionVerification.PlanValidation.Checker
  alias Orbital.MissionVerification.PlanValidation.Circuit, as: Oracle

  defp load(name),
    do:
      ReferenceMission.load!(
        Application.app_dir(:orbital_mission_reference, "priv/studies/#{name}.json")
      )

  defp record,
    do:
      Application.app_dir(:orbital_components, "priv/examples/circuit_cell.json")
      |> File.read!()
      |> :json.decode()

  defp design,
    do: %{
      "series" => 7,
      "parallel" => 4,
      "charge_converter_efficiency" => 0.9,
      "discharge_converter_efficiency" => 0.9
    }

  defp study,
    do: %{
      "initial_soc" => 0.6,
      "temperature_k" => 298,
      "max_depth_of_discharge" => 0.84,
      "phase_load_w" => %{},
      "generation" => %{"kind" => "constant", "power_w" => 0}
    }

  test "conditioned cell grids and fidelity" do
    assert [] == Orbital.Components.FidelityDeclaration.issues(Cell.fidelity_declaration())

    assert_raise ArgumentError, fn ->
      Cell.configuration!(
        put_in(record(), ["facts", "charge_ohm_263", "conditions", "temperature", "value"], 265),
        design(),
        study()
      )
    end

    assert_raise ArgumentError, fn ->
      Cell.configuration!(
        put_in(record(), ["facts", "entropy_v_k", "points", Access.at(1), Access.at(0)], 0.11),
        design(),
        study()
      )
    end
  end

  test "mission feasibility changes with cold sag and age" do
    mission = load("reference_energy")
    base = put_in(load("illumination_solar"), ["resources", "sample_steps_s"], [2])
    path = ["resources", "assets", "demo-1", Access.at(0), "configuration"]
    old = get_in(base, path)
    input = Map.merge(study(), Map.take(old, ~w(generation phase_load_w)))
    config = Cell.configuration!(record(), design(), input)
    warm = put_in(base, path, config)
    cold = put_in(base, path, Map.put(config, "temperature_k", 263))

    usage = %{
      "calendar_days" => 1825,
      "calendar_k" => 298,
      "mean_soc" => 0.8,
      "throughput_ah" => 12000,
      "cycle_k" => 298,
      "depth" => 0.8
    }

    {capacity, resistance} =
      Orbital.MissionAnalysis.Resource.Battery.Ageing.factors(config["cell"]["ageing"], usage)

    assert_in_delta capacity, 0.79428, 1.0e-5
    assert_in_delta resistance, 1.47691, 1.0e-5
    aged = put_in(base, path, Map.put(config, "usage", usage))

    # Integrate the same cell's open-circuit curve at the three SOC limits.
    cell = config["cell"]

    wh = fn z ->
      area =
        Enum.zip(cell["soc"], cell["ocv_v"])
        |> Enum.chunk_every(2, 1, :discard)
        |> Enum.sum_by(fn [{a, x}, {b, y}] ->
          width = max(0, min(z, b) - a)
          width * (x + 0.5 * width * (y - x) / (b - a))
        end)

      area * cell["capacity_ah"] * config["series"] * config["parallel"]
    end

    assert_in_delta wh.(1), 312.9, 1.0e-10
    assert_in_delta wh.(config["initial_soc"]), 179.4492, 1.0e-10
    assert_in_delta wh.(1 - config["max_depth_of_discharge"]), 44.37216, 1.0e-10

    energy =
      put_in(base, path, %{
        old
        | "capacity_wh" => wh.(1),
          "initial_wh" => wh.(config["initial_soc"]),
          "reserve_wh" => wh.(1 - config["max_depth_of_discharge"]),
          "charge_efficiency" => config["charge_converter_efficiency"],
          "discharge_efficiency" => config["discharge_converter_efficiency"]
      })

    for {s, n} <- [{energy, 1}, {warm, 1}, {cold, 0}, {aged, 0}] do
      report = Reference.run!(mission, s)
      assert length(report["activities"]) == n
      assert report["attitude_planning"]["resource_feasibility"]["status"] == "supported"
    end

    snapshot = PlanRevision.Reference.create!(mission, warm)
    result = Checker.snapshot(snapshot)
    assert result["status"] == "passed", inspect(result, limit: 12)

    assert_raise ArgumentError, ~r/Wh-only/, fn ->
      PlanRevision.Prediction.state_at!(snapshot, warm["horizon"]["ends_at_s"])
    end

    [model] =
      get_in(
        snapshot,
        ~w(payload report attitude_planning resource_feasibility assets demo-1 models)
      )

    assert {[%{"severity" => "unsupported"}], %{}} =
             Oracle.verify(config, [%{a: 0, b: 100}], Map.put(model, :paired, true), [2], "pack")

    assert {[%{"severity" => "unsupported"}], %{}} =
             Oracle.verify(config, [%{a: 0, b: 86401}], model, [2], "pack")

    changed =
      put_in(
        snapshot,
        ~w(payload report attitude_planning resource_feasibility assets demo-1 models) ++
          [Access.at(0), "levels", Access.at(0), "samples", Access.at(1), "state", "soc"],
        0.01
      )

    refute Checker.snapshot(changed)["status"] == "passed"
  end

  test "power orbit and RC charge taper converge against independent integration" do
    c = Cell.configuration!(record(), design(), study())

    b =
      Map.merge(c["cell"], %{
        "soc" => [0, 1],
        "ocv_v" => [3.1, 4.15],
        "entropy_v_k" => [0, 0],
        "discharge_ohm" => List.duplicate([0.055, 0.03], 5),
        "charge_ohm" => List.duplicate([0.055, 0.03], 5),
        "rc" => %{"resistance_ohm" => List.duplicate(0.035, 5), "capacitance_f" => 30 / 0.035}
      })

    c =
      Map.merge(c, %{
        "cell" => b,
        "initial_soc" => 0.6,
        "series" => 1,
        "parallel" => 1,
        "charge_converter_efficiency" => 1,
        "discharge_converter_efficiency" => 1
      })

    oracle = Oracle.prepare(c)
    model = Circuit.prepare(c)
    target = Oracle.integrate(oracle, [0.6, 0, 0, 0, 0], 3, 3600)
    [soc, v | _] = Oracle.integrate(oracle, target, -6, 1800)

    for h <- [60, 10, 2, 0.5] do
      s =
        Enum.reduce([{3, 3600}, {-6, 1800}], Circuit.initial(c), fn {net, dt}, state ->
          Enum.reduce(1..round(dt / h), state, fn _, x ->
            {:ok, y, _} = Circuit.step(x, model, 298, net, h)
            y
          end)
        end)

      assert_in_delta s["soc"], soc, if(h == 60, do: 1.0e-4, else: 1.0e-5)
      assert_in_delta s["polarization_v"], v, if(h == 60, do: 0.002, else: 0.0002)
    end

    [z, w | _] = Oracle.integrate(oracle, [0.9, 0, 0, 0, 0], 20, 240)
    {:ok, s, r} = Circuit.step(%{Circuit.initial(c) | "soc" => 0.9}, model, 298, 20, 240)
    assert r.metrics["cv_substeps"] > 0
    assert_in_delta s["soc"], z, 1.0e-4
    assert_in_delta s["polarization_v"], w, 0.002

    # Fixed resistance makes the whole taper a single linear system.
    linear = put_in(c, ["cell", "charge_ohm"], List.duplicate([0.04, 0.04], 5))
    start = %{Circuit.initial(linear) | "soc" => 0.96}
    [z, w, _, _, heat] = Oracle.integrate(Oracle.prepare(linear), [0.96, 0, 0, 0, 0], 20, 120)
    {:ok, s, r} = Circuit.step(start, Circuit.prepare(linear), 298, 20, 120)
    assert r.metrics["cv_substeps"] == 1
    assert r.metrics["substeps"] == 1
    assert_in_delta s["soc"], z, 1.0e-10
    assert_in_delta s["polarization_v"], w, 1.0e-10
    assert_in_delta s["heat_j"], heat, 1.0e-7
  end
end
