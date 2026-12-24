defmodule Orbital.Bench.PlanRevision.ThermalTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.MissionReference.PlanRevision.{Reference, Prediction, Advance}
  alias Orbital.MissionVerification.PlanValidation.{Checker, Operations}
  alias Orbital.MissionReference.Operations.Scenario
  alias Orbital.MissionReference.IndependentPlanFixture, as: F
  @t 820_497_600
  setup_all do
    m =
      ReferenceMission.load!(
        Application.app_dir(
          :orbital_mission_reference,
          "priv/studies/thermal_cooldown_reference.json"
        )
      )

    s =
      ReferenceMission.load!(
        Application.app_dir(
          :orbital_mission_reference,
          "priv/studies/thermal_cooldown_planning.json"
        )
      )

    {:ok, mission: m, study: s, root: Reference.create!(m, s)}
  end

  test "payload limit withholds service, RK4 checks heater evidence and checkpoint carries latches",
       c do
    s =
      ReferenceMission.load!(
        Application.app_dir(
          :orbital_mission_reference,
          "priv/studies/thermal_network_planning.json"
        )
      )

    root = Reference.create!(c.mission, s)
    refute Enum.any?(root["payload"]["report"]["activities"], &(&1["request_id"] == "service"))
    checked = Checker.snapshot(root)
    assert checked["status"] == "passed", inspect(checked["issues"])
    u = Prediction.update!(root, @t + 60)

    assert u["assets"]["demo-3"]["thermal_network_state"]["network"]["heaters"] == %{
             "strip" => false
           }

    advanced = Advance.run!(root, u)
    assert is_map(advanced.execution_checkpoint)
    child = advanced.revised_snapshot
    assert Checker.snapshot(child)["status"] == "passed"
    [battery, network] = child["payload"]["inputs"]["study"]["resources"]["assets"]["demo-3"]
    saved = u["assets"]["demo-3"]
    assert battery["configuration"]["initial_wh"] == saved["battery_energy_wh"]["battery"]

    for n <- network["configuration"]["nodes"] do
      assert n["initial_temperature_k"] ==
               saved["thermal_network_state"]["network"]["temperature_k"][n["id"]]
    end

    for h <- network["configuration"]["heaters"] do
      assert h["initially_on"] == saved["thermal_network_state"]["network"]["heaters"][h["id"]]
    end

    bad = put_in(u, ["assets", "demo-3", "thermal_network_state", "network", "heaters"], %{})
    assert_raise ArgumentError, fn -> Advance.accept!(root, bad) end

    path = [
      "payload",
      "report",
      "attitude_planning",
      "resource_feasibility",
      "assets",
      "demo-3",
      "models",
      Access.at(0),
      "levels",
      Access.at(0),
      "samples",
      Access.at(1)
    ]

    for field <- [
          ["metrics", "heater_load_w"],
          ["state", "temperature_k", "pack"],
          ["metrics", "surface_loads", Access.at(0), "earth_ir_w"]
        ] do
      altered = update_in(root, path ++ field, &(&1 + 2))

      assert Enum.any?(
               Checker.snapshot(altered)["issues"],
               &(&1["code"] == "thermal_network_history")
             )
    end
  end

  test "automatic declared cooldown enables service and independent analytic checking", c do
    acts = c.root["payload"]["report"]["activities"]
    assert Enum.sort(Enum.map(acts, & &1["request_id"])) == ["cooldown", "service"]
    assert Checker.snapshot(c.root)["status"] == "passed"
    s = Map.delete(c.study, "scheduling")
    without = Orbital.MissionReference.Attitude.Reference.run!(c.mission, s)
    refute Enum.any?(without["activities"], &(&1["request_id"] == "service"))
  end

  test "the independent history checks absorbed power against midpoint attitude", c do
    solar = %{
      "irradiance_w_m2" => 1000,
      "shadow_model" => "cylindrical_point_sun",
      "event_search" => %{
        "max_check_step_s" => 10,
        "time_tolerance_s" => 0.001,
        "max_iterations" => 48,
        "max_evaluations" => 10000
      },
      "surfaces" =>
        for(
          axis <- [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]],
          do: %{"normal_body" => axis, "area_m2" => 0.001, "absorptivity" => 0.1}
        )
    }

    study =
      put_in(
        c.study,
        [
          "resources",
          "assets",
          "demo-3",
          Access.filter(&(&1["model"] == "thermal")),
          "configuration",
          "solar_absorption"
        ],
        solar
      )

    snapshot = Reference.create!(c.mission, study)
    checked = Checker.snapshot(snapshot)
    assert checked["status"] == "passed", inspect(checked["issues"])

    path = [
      "payload",
      "report",
      "attitude_planning",
      "resource_feasibility",
      "assets",
      "demo-3",
      "models",
      Access.filter(&(&1["id"] == "node")),
      "levels",
      Access.at(0),
      "samples",
      Access.at(1),
      "metrics",
      "absorbed_solar_w"
    ]

    bad = update_in(snapshot, path, &(&1 + 1))
    assert Enum.any?(Checker.snapshot(bad)["issues"], &(&1["code"] == "thermal_schema"))
  end

  test "independent replay follows terminal cooling after the final service", c do
    study = put_in(c.study, ["horizon", "terminals", "demo-3", "mode"], "cool")
    snapshot = Reference.create!(c.mission, study)
    checked = Checker.snapshot(snapshot)
    assert checked["status"] == "passed", inspect(checked["issues"])

    final_temperature = fn snapshot ->
      snapshot["payload"]["report"]["attitude_planning"]["resource_feasibility"]["assets"][
        "demo-3"
      ]["models"]
      |> Enum.find(&(&1["id"] == "node"))
      |> Map.fetch!("levels")
      |> hd()
      |> get_in(["final_state", "temperature_k"])
    end

    assert final_temperature.(snapshot) < final_temperature.(c.root)
  end

  test "temperature packet is required, quality-bounded and carried through a running cooldown",
       c do
    u = Prediction.update!(c.root, @t + 25)
    assert is_number(u["assets"]["demo-3"]["thermal_temperature_k"]["node"])
    assert u["assets"]["demo-3"]["quality"]["bounds"]["thermal_error_k"] == %{"node" => 0}
    bad = update_in(u, ["assets", "demo-3"], &Map.delete(&1, "thermal_temperature_k"))
    assert_raise ArgumentError, fn -> Advance.run!(c.root, bad) end
    bad = put_in(u, ["assets", "demo-3", "quality", "bounds", "thermal_error_k", "node"], 1)
    assert Advance.run!(c.root, bad).review["status"] == "state_quality_rejected"
    child = Advance.run!(c.root, u).revised_snapshot
    assert Checker.snapshot(child)["status"] == "passed"

    model =
      Enum.find(
        child["payload"]["inputs"]["study"]["resources"]["assets"]["demo-3"],
        &(&1["model"] == "thermal")
      )

    assert model["configuration"]["initial_temperature_k"] ==
             u["assets"]["demo-3"]["thermal_temperature_k"]["node"]
  end

  test "independent checker rejects coherently false temperature histories and missed limits",
       c do
    bad =
      update_in(
        c.root,
        [
          "payload",
          "report",
          "attitude_planning",
          "resource_feasibility",
          "assets",
          "demo-3",
          "models"
        ],
        fn models ->
          Enum.map(models, fn m ->
            if m["id"] == "node",
              do:
                Map.update!(m, "levels", fn levels ->
                  Enum.map(levels, &put_in(&1, ["final_state", "temperature_k"], 300))
                end),
              else: m
          end)
        end
      )
      |> F.rehash()

    assert Enum.any?(Checker.snapshot(bad)["issues"], &(&1["code"] == "thermal_boundary_state"))

    bad =
      update_in(
        c.root,
        ["payload", "inputs", "study", "resources", "assets", "demo-3"],
        fn models ->
          Enum.map(models, fn m ->
            if m["id"] == "node",
              do: put_in(m, ["configuration", "maximum_temperature_k"], 303),
              else: m
          end)
        end
      )
      |> F.bind()

    assert Enum.any?(Checker.snapshot(bad)["issues"], &(&1["code"] == "thermal_hot_limit"))

    bad =
      update_in(
        c.root,
        ["payload", "inputs", "study", "resources", "assets", "demo-3"],
        fn models ->
          Enum.map(models, fn m ->
            if m["id"] == "node",
              do: put_in(m, ["configuration", "phase_heat_w", "activity"], 1),
              else: m
          end)
        end
      )
      |> F.bind()

    assert Checker.snapshot(bad)["status"] == "partial"
  end

  test "multi-cycle thermal replay checks independent handoffs and single-charge cooldown history",
       c do
    script =
      ReferenceMission.load!(
        Application.app_dir(
          :orbital_mission_reference,
          "priv/studies/thermal_cooldown_operations.json"
        )
      )

    Process.put(:artifacts, %{})

    report =
      Scenario.run!(c.mission, c.study, script, fn name, v ->
        Process.put(:artifacts, Map.put(Process.get(:artifacts), name, v))
      end)

    assert report["verification_status"] == "passed"
    assert Operations.validate(report, F.load(Process.get(:artifacts)))["status"] == "passed"
    assert report["execution_summary"]["accepted_completion_count"] == 2
  end

  @tag timeout: 60000
  test "radiative energy and temperatures track independent RK4 through sunlight and eclipse" do
    alias Orbital.MissionAnalysis.Resource.{ThermalNetwork, Battery}
    alias Orbital.MissionVerification.PlanValidation.Network

    s =
      Application.app_dir(
        :orbital_mission_reference,
        "priv/studies/thermal_network_planning.json"
      )
      |> File.read!()
      |> Orbital.Components.Catalog.decode!()

    [b, m] = s["resources"]["assets"]["demo-3"]

    c =
      m["configuration"]
      |> update_in(["nodes"], fn rows ->
        Enum.map(rows, fn row ->
          Map.merge(row, %{
            "heat_capacity_j_k" => 1000,
            "initial_temperature_k" => 279.0,
            "operating" => [220, 350]
          })
        end)
      end)

    alias Orbital.Astro.{Environment.FixedEnvironment, SphericalScene}
    alias Orbital.Foundation.{CentralBody, Epoch, Frame, Pointing, StateVector}
    frame = Frame.earth_inertial_j2000()
    body = CentralBody.earth()

    env =
      FixedEnvironment.new!(frame, Epoch.new!(0, :utc),
        sun_direction: {1, 0, 0},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0,
        starts_at_s: -1,
        ends_at_s: 5401
      )

    scene = SphericalScene.new!(body, frame, :utc, {FixedEnvironment, env})
    {:ok, net, _} = ThermalNetwork.prepare(nil, scene, c)
    bc = b["configuration"] |> Map.merge(%{"initial_wh" => 30, "capacity_wh" => 30})
    {:ok, bat, _} = Battery.prepare(nil, nil, bc)
    net = Map.put(net, :battery, %{session: bat, initial: Battery.initial(bat)})
    init = ThermalNetwork.initial(net)

    for h <- [60, 20, 5] do
      {x, _, err, loss_error, throughput} =
        Enum.reduce(1..div(5400, h), {init, Network.initial(c), 0.0, 0.0, 0.0}, fn i,
                                                                                   {x, y, err,
                                                                                    res,
                                                                                    throughput} ->
          p = %{
            "power_load_w" => 0.0,
            "network_heat_w" => %{"bus" => if(i * h <= 3600, do: 3.0, else: 0.0)},
            "network_operating" => [],
            "network_rejection_w_k" => %{}
          }

          input = %{
            epoch_s: i * h - h / 2,
            mode: %{"name" => "idle", "parameters" => p},
            phase: "hold",
            interval_start_s: (i - 1) * h
          }

          lit = i * h <= 3600

          state =
            StateVector.new!(
              {if(lit, do: 7000, else: -7000), 0, 0},
              {0, 7, 0},
              Epoch.new!(input.epoch_s, :utc),
              frame
            )

          input =
            Map.merge(input, %{
              spacecraft_state: state,
              pointing: Pointing.new!(frame, {1, 0, 0, 0})
            })

          f = if lit, do: 0.0, else: :math.pow(body.equatorial_radius_km / 7000, 2)
          rad = 5.670374419e-8 * 0.9 * 0.05
          q = if(lit, do: 0.2 * 0.05 * 1361, else: 0.9 * 0.05 * 237 * f) + rad * (1 - f) * 81
          {:ok, a, r} = ThermalNetwork.step(x, input, h, net)

          {b, load, heat, loss} =
            Network.integrate(c, y, p, "idle", "hold", %{"radiator" => {q, rad}}, h)

          assert load == r.metrics["heater_load_w"]
          delta = Enum.max(for {k, t} <- b["temperature_k"], do: abs(a["temperature_k"][k] - t))

          {a, b, max(delta, err), res + abs(loss - r.metrics["integrated_rejected_heat_j"]),
           throughput + heat + abs(loss)}
        end)

      assert err < 0.01
      assert loss_error / throughput < 1.0e-3
      assert_in_delta x["heater_energy_j"] / 12, if(h == 5, do: 525, else: 540), 1.0e-8
      assert_in_delta x["energy_wh"], 30 - x["heater_energy_j"] / 3600, 1.0e-9
    end
  end
end
