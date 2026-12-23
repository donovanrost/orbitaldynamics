defmodule Orbital.Bench.Resource.ReactionWheelReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ReactionWheelQualityCases
  alias Orbital.MissionAnalysis.Resource.ReactionWheels, as: Wheels
  alias Orbital.MissionReference.Attitude.Reference, as: Planner
  alias Orbital.MissionReference.PlanRevision.{Reference, Prediction, Advance, Snapshot}
  alias Orbital.MissionReference.Operations.Scenario
  alias Orbital.MissionVerification.PlanValidation.{Checker, Operations}

  setup_all do
    {m, s} = ReactionWheelQualityCases.inputs("unloaded")
    snapshot = Reference.create!(m, s)
    {:ok, mission: m, study: s, snapshot: snapshot}
  end

  defp wheel_levels(r),
    do:
      r["attitude_planning"]["resource_feasibility"]["assets"]["demo-3"]["models"]
      |> Enum.find(&(&1["id"] == "wheels"))
      |> Map.fetch!("levels")

  test "JSON wheel timing controls acquisition, survives policy validation and passes independent wheel accounting" do
    {mission, study} = ReactionWheelQualityCases.inputs("feasible_slew")
    key = ["attitude", "assets", "demo-3", "wheel_timing_resource_id"]
    scalar = Planner.run!(mission, study)
    [baseline] = scalar["attitude_planning"]["transitions"]
    refute Map.has_key?(baseline, "wheel_timing")

    wheel_study =
      study
      |> put_in(key, "wheels")
      |> put_in(
        ["resources", "assets", "demo-3", Access.at(1), "configuration", "momentum_capacity_nms"],
        [1.4, 1.4, 1.4]
      )

    report = Planner.run!(mission, wheel_study)

    assert report["assumptions"]["attitude"]["assets"]["demo-3"]["wheel_timing"]["resource_id"] ==
             "wheels"

    [transition] = report["attitude_planning"]["transitions"]
    slew = transition["wheel_timing"]["slew"]
    assert slew["rate_binding"] == "wheel_momentum:3"
    assert slew["rate_limit_deg_s"] < 2
    assert transition["required_s"] > baseline["required_s"]
    assert Enum.all?(wheel_levels(report), &(&1["status"] == "supported"))

    assert {[], _} =
             Orbital.MissionVerification.PlanValidation.Wheels.check(
               %{"study" => wheel_study, "mission" => mission},
               report,
               "wheel_timing"
             )

    for id <- ["missing", "battery"] do
      assert_raise ArgumentError, ~r/wheel timing requires/, fn ->
        Planner.run!(mission, put_in(study, key, id))
      end
    end
  end

  test "scheduled unloading changes the predicted state before service and restores feasibility" do
    run = fn id ->
      {mission, study} = ReactionWheelQualityCases.inputs(id)

      Planner.run!(
        mission,
        put_in(study, ["attitude", "assets", "demo-3", "wheel_timing_resource_id"], "wheels")
      )
    end

    report = run.("unloaded")
    assert Enum.map(report["activities"], & &1["request_id"]) == ["unload", "service"]
    [unload, service] = report["attitude_planning"]["transitions"]
    assert_in_delta List.last(unload["wheel_timing"]["final_wheel_momentum_nms"]), 0.4, 1.0e-12

    assert_in_delta List.last(service["wheel_timing"]["initial_wheel_momentum_nms"]),
                    -0.3,
                    1.0e-12

    terminal =
      get_in(report, [
        "attitude_planning",
        "horizon_coverage",
        "assets",
        "demo-3",
        "terminal_motion"
      ])

    assert_in_delta List.last(terminal["wheel_timing"]["final_wheel_momentum_nms"]), 0.9, 1.0e-12
    assert run.("saturated")["activities"] == []
  end

  test "an early unload is refused when a later acquisition no longer fits" do
    {m, s} = ReactionWheelQualityCases.inputs("unloaded")
    [unload, first] = m["requests"]
    t = m["epoch_s"]

    last =
      first
      |> Map.merge(%{"id" => "last", "starts_at_s" => t + 130, "ends_at_s" => t + 140})
      |> put_in(
        ["parameters", "quaternion_wxyz"],
        Tuple.to_list(Orbital.Foundation.Quaternion.increment({0, 0, 60}))
      )

    m =
      m
      |> Map.put("duration_s", 200)
      |> Map.put("requests", [Map.put(unload, "value", 1), first, last])
      |> put_in(["assets", Access.at(0), "resource_budgets", "service_tokens"], 2)

    protected =
      for r <- [first, last] do
        %{
          "request_id" => r["id"],
          "asset_id" => "demo-3",
          "starts_at_s" => r["starts_at_s"],
          "ends_at_s" => r["ends_at_s"]
        }
      end

    s =
      s
      |> put_in(["horizon", "ends_at_s"], t + 200)
      |> put_in(["path_constraints", "assets", "demo-3", "activity_modes", "last"], "work")
      |> put_in(["scheduling", "protected_activities"], protected)
      |> put_in(["attitude", "assets", "demo-3", "wheel_timing_resource_id"], "wheels")
      |> update_in(["resources", "assets", "demo-3", Access.at(1), "configuration"], fn c ->
        Map.merge(c, %{
          "disturbance_torque_body_nm" => [0, 0, 0],
          "momentum_capacity_nms" => [1.4, 1.4, 1.4]
        })
      end)

    report = Planner.run!(m, s)
    assert Enum.map(report["activities"], & &1["request_id"]) == ["service", "last"]
    decision = Enum.find(report["selection_decisions"], &(&1["request_id"] == "unload"))
    [attempt | _] = decision["attitude_assessment"]["attempts"]
    assert attempt["outgoing"]["destination_epoch_s"] == t + 130
    assert attempt["outgoing"]["reason"] == "insufficient_transition_time"
    assert attempt["outgoing"]["wheel_timing"]["zero_momentum_required_s"] < 50
  end

  test "wheel timing reports both signed changes, including the return to the terminal" do
    {m, s} = ReactionWheelQualityCases.inputs("feasible_slew")

    s =
      s
      |> put_in(["attitude", "assets", "demo-3", "wheel_timing_resource_id"], "wheels")
      |> update_in(["resources", "assets", "demo-3", Access.at(1), "configuration"], fn c ->
        Map.merge(c, %{
          "unload_modes" => %{},
          "initial_momentum_nms" => [0, 0, 0.3],
          "momentum_capacity_nms" => [1.4, 1.4, 1.4]
        })
      end)

    r = Planner.run!(m, s)
    assert r["attitude_planning"]["planning_status"] == "supported"
    assert [outbound, inbound] = r["attitude_planning"]["wheel_timing_changes"]
    assert outbound["duration_change_s"] < 0
    assert inbound["duration_change_s"] > 0
    assert inbound["to_activity_id"] == :null

    terminal =
      get_in(r, ["attitude_planning", "horizon_coverage", "assets", "demo-3", "terminal_motion"])

    assert inbound["duration_change_s"] == terminal["wheel_timing"]["duration_change_s"]

    for level <- wheel_levels(r) do
      actual = level["final_state"] |> Wheels.vector() |> Tuple.to_list()

      for {x, y} <- Enum.zip(actual, terminal["wheel_timing"]["final_wheel_momentum_nms"]),
          do: assert_in_delta(x, y, 1.0e-10)
    end
  end

  test "reference cases independently match slew conservation, disturbance saturation and actual external unloading",
       %{snapshot: s} do
    result = ReactionWheelQualityCases.run!()
    assert result["status"] == "passed"
    [slew, saturated, unloaded] = result["cases"]
    assert slew["scheduled_request_ids"] == ["service"]
    assert saturated["planning_status"] == "violated" and saturated["scheduled_request_ids"] == []
    assert unloaded["scheduled_request_ids"] == ["unload", "service"]

    for level <- slew["wheel_levels"] do
      assert_in_delta level["state_extrema"]["wheel_3_momentum_nms"]["min"],
                      -50 * 2 * :math.pi() / 180,
                      1.0e-8

      assert_in_delta level["state_extrema"]["wheel_3_momentum_nms"]["max"],
                      50 * 2 * :math.pi() / 180,
                      1.0e-8
    end

    for l <- wheel_levels(s["payload"]["report"]),
        do: assert_in_delta(elem(Wheels.vector(l["final_state"]), 2), 0.9, 1.0e-8)
  end

  test "execution binds all four rotors and disallows uncommanded minimax null momentum", ctx do
    for law <- ~w(pseudoinverse minimax) do
      study =
        ctx.study
        |> update_in(["attitude", "assets", "demo-3"], &Map.delete(&1, "rigid_body"))
        |> update_in(
          ["resources", "assets", "demo-3", Access.at(1), "configuration"],
          fn config ->
            Map.merge(config, %{
              "wheel_axes_body" => config["wheel_axes_body"] ++ [[0, 0, 1]],
              "allocation" => law,
              "initial_momentum_nms" => [0, 0, 0, 0],
              "momentum_capacity_nms" => [1, 1, 1, 1],
              "max_motor_torque_nm" => [1, 1, 1, 1]
            })
          end
        )

      snapshot = Reference.create!(ctx.mission, study)
      update = Prediction.update!(snapshot, ctx.mission["epoch_s"] + 60)
      path = ["assets", "demo-3", "wheel_momentum_nms", "wheels"]
      [_, _, a, b] = get_in(update, path)
      assert_in_delta a, 0.05, 1.0e-9
      assert_in_delta b, a, 1.0e-12
      child = Advance.run!(snapshot, update).revised_snapshot
      assert Checker.snapshot(child)["status"] == "passed"

      if law == "minimax" do
        bad = put_in(update, path, [0, 0, a + 0.01, b - 0.01])
        assert_raise ArgumentError, ~r/minimax/, fn -> Advance.run!(snapshot, bad) end
      end
    end
  end

  test "wheel state survives an advance and a later same-horizon replan without resetting or replaying the unload",
       %{snapshot: s, mission: m} do
    t = m["epoch_s"] + 60
    u = Prediction.update!(s, t)
    assert u["completed_request_ids"] == ["unload"]
    assert_in_delta Enum.at(u["assets"]["demo-3"]["wheel_momentum_nms"]["wheels"], 2), 0.1, 1.0e-8
    r = Advance.run!(s, %{u | "protect_request_ids" => ["service"]})
    assert r.review["status"] == "ready_for_review"
    child = r.revised_snapshot
    assert Reference.source!(child)
    [battery, wheels] = child["payload"]["inputs"]["study"]["resources"]["assets"]["demo-3"]
    refute Map.has_key?(wheels["configuration"], "initial_wh")
    assert_in_delta Enum.at(wheels["configuration"]["initial_momentum_nms"], 2), 0.1, 1.0e-8
    assert_in_delta battery["configuration"]["initial_wh"], 10 - 12 * 20 / 3600, 1.0e-8

    assert child["payload"]["inputs"]["mission"]["assets"]
           |> hd()
           |> get_in(["resource_budgets", "unload_tokens"]) == 0

    assert Enum.map(r.candidate_report["activities"], & &1["request_id"]) == ["service"]

    for l <- wheel_levels(r.candidate_report),
        do: assert_in_delta(elem(Wheels.vector(l["final_state"]), 2), 0.9, 1.0e-8)

    change = %{
      "revision_id" => "retain_wheel_state",
      "protect_request_ids" => [],
      "add_requests" => [],
      "unavailable_asset_ids" => [],
      "scheduling" => %{"strategy" => "greedy", "max_trials" => 1}
    }

    again = Reference.revise!(child, change)
    assert again.review["status"] == "ready_for_review"

    assert again.revised_snapshot["payload"]["inputs"]["execution"] ==
             child["payload"]["inputs"]["execution"]

    for l <- wheel_levels(again.candidate_report),
        do: assert_in_delta(elem(Wheels.vector(l["final_state"]), 2), 0.9, 1.0e-8)

    for bad <- [
          update_in(u, ["assets", "demo-3"], &Map.delete(&1, "wheel_momentum_nms")),
          put_in(u, ["assets", "demo-3", "wheel_momentum_nms", "wheels"], [0, 0])
        ] do
      assert_raise ArgumentError, fn -> Advance.run!(s, bad) end
    end

    # The independent checker binds the new state structurally and independently checks stationary wheel accounting.
    assert Checker.snapshot(child)["status"] == "passed"
  end

  test "scripted execution replay carries the same rotor state and the validator independently checks stationary wheel accounting",
       %{mission: m, study: study} do
    script = %{
      "scenario_id" => "wheel_replay",
      "mission_manifest" => "wheel_momentum_reference.json",
      "planning_study" => "wheel_momentum_planning.json",
      "steps" => [
        %{
          "id" => "execute_unload",
          "kind" => "advance",
          "expected_status" => "ready_for_review",
          "as_of_s" => m["epoch_s"] + 60,
          "not_executed_request_ids" => [],
          "energy_losses_wh" => %{},
          "protect_request_ids" => ["service"],
          "scheduling" => %{"strategy" => "greedy", "max_trials" => 1}
        }
      ]
    }

    Process.put(:wheel_artifacts, %{})

    r =
      Scenario.run!(m, study, script, fn name, v ->
        Process.put(:wheel_artifacts, Map.put(Process.get(:wheel_artifacts), name, v))
      end)

    assert r["verification_status"] == "passed" and r["run_status"] == "completed"
    u = hd(r["steps"])["state_update"]
    assert_in_delta Enum.at(u["assets"]["demo-3"]["wheel_momentum_nms"]["wheels"], 2), 0.1, 1.0e-8
    files = Process.get(:wheel_artifacts)
    checked = Operations.validate(r, fn name -> Map.fetch(files, name) end)
    assert checked["status"] == "passed"
    assert Enum.all?(checked["issues"], &(&1["severity"] == "unsupported"))
  end

  test "unloading has real costs and cannot be skipped or placed in an ordinary mode", %{
    snapshot: snapshot,
    mission: m,
    study: s
  } do
    zero = put_in(m, ["assets", Access.at(0), "resource_budgets", "unload_tokens"], 0)
    assert {:error, _} = Planner.run_profiled(zero, s)

    wrong =
      put_in(s, ["path_constraints", "assets", "demo-3", "activity_modes", "unload"], "idle")

    assert {:error, _} = Planner.run_profiled(m, wrong)
    u = Prediction.update!(snapshot, m["epoch_s"] + 40)
    u = %{u | "completed_request_ids" => [], "not_executed_request_ids" => ["unload"]}
    # Declare the state after holding rather than unloading: h = 0.02 * 40.
    u = put_in(u, ["assets", "demo-3", "wheel_momentum_nms", "wheels"], [0, 0, 0.8])
    u = put_in(u, ["assets", "demo-3", "resource_budgets", "unload_tokens"], 1)
    r = Advance.run!(snapshot, u)
    assert r.review["status"] == "unsupported_revision" and r.revised_snapshot == :null
    assert r.candidate_report["attitude_planning"]["planning_status"] == "violated"
  end

  test "inertia mismatch and duplicate arrays cannot introduce ambiguous physics", %{
    mission: m,
    study: s
  } do
    bad =
      put_in(
        s,
        [
          "resources",
          "assets",
          "demo-3",
          Access.at(1),
          "configuration",
          "inertia_tensor_kg_m2"
        ],
        [[40, 0, 0], [0, 50, 0], [0, 0, 50]]
      )

    assert {:error, _} = Planner.run_profiled(m, bad)

    duplicate =
      update_in(s, ["resources", "assets", "demo-3"], fn [b, w] ->
        [b, w, Map.put(w, "id", "other_wheels")]
      end)

    assert {:error, _} = Planner.run_profiled(m, duplicate)
    assert Snapshot.verify!(Reference.create!(m, s))
  end
end
