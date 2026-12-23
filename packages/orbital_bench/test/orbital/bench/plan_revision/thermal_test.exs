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
end
