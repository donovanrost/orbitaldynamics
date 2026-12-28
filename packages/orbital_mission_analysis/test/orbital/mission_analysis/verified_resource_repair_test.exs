defmodule Orbital.MissionAnalysis.VerifiedResourceRepairTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Trajectory}
  alias Orbital.MissionAnalysis.{Asset, Attitude, Path, Request, Resource, WindowRefinement}
  alias Orbital.MissionAnalysis.RepeatedServiceQualityCases.{Model, Guard}
  alias Orbital.MissionAnalysis.Scheduling.VerifiedRoute

  @phases ~w(activity brake hold slew_accelerate slew_cruise slew_decelerate settle ramp_to_tracking)
  @zero_heat Map.new(@phases, &{&1, 0})
  @modes %{
    "recovery" => %{"power_load_w" => 0, "thermal_heat_w" => 0, "thermal_rejection_w_k" => 0},
    "good" => %{"power_load_w" => 0, "thermal_heat_w" => 0, "thermal_rejection_w_k" => 0},
    "bad" => %{"power_load_w" => 3600, "thermal_heat_w" => 2000, "thermal_rejection_w_k" => 0}
  }
  @battery %{
    "initial_wh" => 5,
    "capacity_wh" => 5,
    "reserve_wh" => 1,
    "charge_efficiency" => 1,
    "discharge_efficiency" => 1,
    "phase_load_w" => @zero_heat,
    "generation" => %{"kind" => "constant", "power_w" => 0}
  }
  @thermal %{
    "initial_temperature_k" => 300,
    "heat_capacity_j_k" => 100,
    "sink_temperature_k" => 290,
    "conductance_w_k" => 0,
    "minimum_temperature_k" => 280,
    "maximum_temperature_k" => 320,
    "phase_heat_w" => @zero_heat
  }
  @wheels %{
    "wheel_axes_body" => [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
    "inertia_tensor_kg_m2" => [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
    "initial_momentum_nms" => [0, 0, 0],
    "momentum_capacity_nms" => [0.05, 0.05, 0.05],
    "max_motor_torque_nm" => [5, 5, 5],
    "disturbance_torque_body_nm" => [0, 0, 0],
    "max_unload_torque_body_nm" => [0, 0, 0],
    "unload_modes" => %{}
  }

  test "battery, thermal and wheel failures select the feasible alternative after full replay" do
    for {name, module, config} <- [
          {"battery", Resource.Battery, @battery},
          {"thermal", Resource.Thermal, @thermal},
          {"wheels", Resource.ReactionWheels, @wheels}
        ] do
      assert {:ok, activities, _, _, attitude, report} = run(name, module, config, @modes)

      assert length(activities) == 1,
             inspect({name, report["repair_failures"], report["idle_status"]})

      [activity] = activities
      assert activity["request_id"] == "good"
      assert attitude["planning_status"] == "supported"
      assert report["demand"]["credited_s"] == %{"bad" => 0, "good" => 10}
      assert [%{"scope" => "resources", "reason" => ^name}] = report["repair_failures"]

      assert [%{"candidate_opportunity_id" => "bad", "scope" => "resources", "reason" => ^name}] =
               report["unresolved"]

      assert report["stop_reason"] == "candidates_exhausted"
    end
  end

  test "accepted extensions leave the repair allowance available" do
    modes = Map.put(@modes, "bad", @modes["good"])
    opts = %{sequential: true, max_repairs: 1}

    assert {:ok, [_, _], _, _, _, report} =
             run("battery", Resource.Battery, @battery, modes, opts)

    assert report["accepted_trials"] == 2 and report["rejected_trials"] == 0
    assert report["stop_reason"] == "candidates_exhausted"

    assert {:ok, [_], _, _, _, limited} =
             run("battery", Resource.Battery, @battery, modes, Map.put(opts, :max_trials, 1))

    assert limited["stop_reason"] == "trial_budget" and
             limited["untried_screened_starts_at_bound"] == 1

    assert {:ok, [], _, _, _, failed} = run("battery", Resource.Battery, @battery, @modes, opts)

    assert failed["stop_reason"] == "repair_budget" and
             failed["untried_screened_starts_at_bound"] == 1

    assert [%{"candidate_opportunity_id" => "bad"}] = failed["unresolved"]
  end

  test "an unsustainable idle load returns no credit and a separate idle violation" do
    modes = put_in(@modes, ["recovery", "power_load_w"], 3600)
    assert {:ok, [], _, _, _, report} = run("battery", Resource.Battery, @battery, modes)
    assert report["idle_status"] == "violated"
    assert report["demand"]["credited_s"] == %{"bad" => 0, "good" => 0}
  end

  defmodule MutableModel do
    alias Orbital.MissionAnalysis.Resource.Battery
    defdelegate prepare(asset, scene, config), to: Battery
    defdelegate initial(session), to: Battery
    defdelegate boundaries(session), to: Battery
    def id, do: "test.mutable_resource"

    def step(state, inputs, dt, session) do
      Process.put(:mutable_resource_calls, Process.get(:mutable_resource_calls, 0) + 1)
      Battery.step(state, inputs, dt, session)
    end
  end

  test "incremental replay preserves complete evidence and only checkpoints declared deterministic models" do
    modes = Map.put(@modes, "bad", @modes["good"])

    for module <- [Resource.Battery, MutableModel] do
      trial = fn force ->
        Process.put(:mutable_resource_calls, 0)

        {:ok, activities, _, _, evidence, report} =
          run("battery", module, @battery, modes, %{sequential: true, force_recompute: force})

        assert length(activities) == 2
        {evidence["physical_sha256"], Process.get(:mutable_resource_calls), report}
      end

      {digest, full, _} = trial.(true)
      {^digest, actual, report} = trial.(false)

      if module == MutableModel do
        assert full > 0 and actual == full
        assert report[:route_proofs] == %{}
        refute Map.has_key?(report["timings_ms"], "resource_prefix_hits")
      else
        assert Map.fetch!(report["timings_ms"], "resource_prefix_hits") > 0
        assert Map.fetch!(report["timings_ms"], "path_hits") > 0
      end
    end
  end

  test "obsolete search carries only completed proofs with matching prepared sessions" do
    flag = :atomics.new(1, [])
    modes = Map.put(@modes, "bad", @modes["good"])
    opts = %{sequential: true, obsolete: flag}

    assert {:obsolete, proofs, %{"verification_performed" => 1}} =
             run("battery", Resource.Battery, @battery, modes, opts)

    assert {:ok, _, _, _, _, repeated} =
             run("battery", Resource.Battery, @battery, modes, %{
               sequential: true,
               route_proofs: proofs
             })

    assert repeated["verification_reused"] == 1

    assert {:ok, _, _, _, _, changed} =
             run("battery", Resource.Battery, %{@battery | "initial_wh" => 4}, modes, %{
               sequential: true,
               route_proofs: proofs
             })

    assert changed["verification_reused"] == 0
  end

  test "fixed-start timing refusal retains the exact transition evidence" do
    run = fn screens ->
      options = %{
        sequential: true,
        global: true,
        checkpoints: false,
        screens: screens,
        first_start: 2
      }

      {:ok, _, [decision | _], _, _} = run("battery", Resource.Battery, @battery, @modes, options)
      hd(decision["attitude_assessment"]["attempts"])
    end

    screened = run.(true)
    assert screened["route_screen"]["rule_id"] == "insufficient_transition_time"
    refute Map.has_key?(screened, "outgoing")
    assert Map.delete(screened, "route_screen") == Map.delete(run.(false), "outgoing")
  end

  test "loose wheels preserve the schedule and battery verdicts through accepted and rejected insertions" do
    wheel = %{
      id: "array",
      module: Resource.ReactionWheels,
      exclusive_cost_keys: [],
      configuration: Map.put(@wheels, "momentum_capacity_nms", [100, 100, 100])
    }

    for modes <- [@modes, Map.put(@modes, "bad", @modes["good"])] do
      run_case = fn extra ->
        opts = %{
          global: true,
          sequential: true,
          checkpoints: true,
          screens: true,
          rigid: true,
          extra: extra
        }

        {:ok, acts, decisions, balances, _} =
          run("battery", Resource.Battery, @battery, modes, opts)

        {acts, Enum.map(decisions, & &1["reason"]), balances}
      end

      expected = run_case.([])
      assert length(elem(expected, 0)) == if(modes == @modes, do: 1, else: 2)
      assert run_case.([wheel]) === expected
    end
  end

  test "sampled battery prefixes end before the replaced return and preserve every level" do
    modes = Map.put(@modes, "bad", @modes["good"])

    for load <- [180, 719.999999, 3600] do
      modes = put_in(modes, ["good", "power_load_w"], load)

      run = fn checkpoints ->
        options = %{sequential: true, global: true, checkpoints: checkpoints, screens: false}

        Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
          run("battery", Resource.Battery, @battery, modes, options)
        end)
      end

      {{:ok, activities, decisions, balances, _}, counts} = run.(true)
      assert counts["battery_prefix_hits"] == 2
      assert counts["battery_intervals_reused"] > 0
      assert {{:ok, ^activities, ^decisions, ^balances, _}, _} = run.(false)
      last = List.last(decisions)["attitude_assessment"]["attempts"] |> hd()

      if load == 719.999999 do
        assert length(activities) == 2
        assert last["status"] == "supported"
      end

      assert length(hd(last["resource_checks"]["models"])["levels"]) == 2
      assert last["incoming"]["hold_placement"] == "parked"
    end
  end

  defp circuit_proposals(first_start, screens) do
    circuit =
      Orbital.MissionAnalysis.CircuitFixture.config() |> Map.put("phase_load_w", @zero_heat)

    modes = %{@modes | "bad" => @modes["good"], "good" => @modes["bad"]}

    options = %{
      sequential: true,
      first_start: first_start,
      global: true,
      checkpoints: true,
      screens: screens
    }

    Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
      run("battery", Resource.Battery, circuit, modes, options)
    end)
  end

  test "inserting before a circuit booking checks the outgoing path before refusing on power" do
    assert {{:ok, [booking], [first, second], _, _}, counts} = circuit_proposals(80, true)
    assert booking["starts_at_s"] == 80
    assert first["reason"] == "selected"
    assert counts["early_resource_assessments"] == 1
    refute counts["early_resource_refusals"]

    [attempt] = second["attitude_assessment"]["attempts"]
    assert attempt["start_s"] == 60
    assert attempt["reason"] == ":resource_feasibility_violated"
    assert attempt["path_checks"]["outgoing"]["status"] == "supported"
  end

  test "a circuit append checks the booked prefix and refuses before sampling paths" do
    assert {{:ok, [booking], [first, second], balances, report}, counts} =
             circuit_proposals(25, true)

    assert counts["early_resource_assessments"] == 2
    assert counts["early_resource_refusals"] == 1
    assert counts["battery_prefix_hits"] == 2
    assert first["reason"] == "selected"
    [attempt] = second["attitude_assessment"]["attempts"]
    assert attempt["reason"] == ":resource_feasibility_violated"
    assert attempt["path_checks"] == %{}

    assert {{:ok, [^booking], [^first, control], ^balances, other}, late} =
             circuit_proposals(25, false)

    refute late["early_resource_assessments"]
    [full] = control["attitude_assessment"]["attempts"]
    assert full["path_checks"]["terminal"]["status"] == "supported"
    assert Map.put(full, "path_checks", %{}) == attempt
    assert report["resource_feasibility"] == other["resource_feasibility"]
  end

  test "an empty fleet timeline checks network heat once before sampling the first booking" do
    network = %{
      "nodes" => [
        %{
          "id" => "bus",
          "initial_temperature_k" => 300,
          "heat_capacity_j_k" => 100,
          "survival" => [150, 500],
          "operating" => [200, 310]
        }
      ],
      "couplings" => [],
      "surfaces" => [],
      "heaters" => [],
      "absolute_tolerance_k" => 0.00001,
      "max_substeps_per_interval" => 1024,
      "phase_heat_w" => Map.new(@phases, &{&1, %{}})
    }

    modes =
      Map.new(@modes, fn {name, mode} ->
        {name,
         %{
           "network_heat_w" => %{"bus" => mode["thermal_heat_w"]},
           "network_operating" => ["bus"],
           "network_rejection_w_k" => %{}
         }}
      end)

    evaluate = fn screens ->
      options = %{global: true, checkpoints: true, screens: screens}

      Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
        run("thermal", Resource.ThermalNetwork, network, modes, options)
      end)
    end

    assert {{:ok, [booking], [bad, good], balances, report}, counts} = evaluate.(true)
    assert counts["early_resource_assessments"] == 2
    assert counts["early_resource_refusals"] == 1
    assert booking["request_id"] == "good"
    assert good["reason"] == "selected"
    [attempt] = bad["attitude_assessment"]["attempts"]
    assert attempt["reason"] == ":resource_feasibility_violated"
    assert attempt["resource_checks"]["status"] == "violated"
    assert attempt["path_checks"] == %{}

    assert {{:ok, [^booking], [control, ^good], ^balances, other}, late} = evaluate.(false)
    refute late["early_resource_assessments"]
    assert control["reason"] == bad["reason"]
    [full] = control["attitude_assessment"]["attempts"]
    assert full["path_checks"]["terminal"]["status"] == "supported"
    assert Map.put(full, "path_checks", %{}) == attempt
    assert report["resource_feasibility"] == other["resource_feasibility"]
  end

  test "a reserve refusal from an optimistic state agrees with sampled battery replay" do
    run = fn screens ->
      options = %{sequential: true, global: true, checkpoints: false, screens: screens}
      run("battery", Resource.Battery, @battery, @modes, options)
    end

    assert {:ok, activities, [first | _], balances, _} = run.(true)
    assert {:ok, ^activities, [control | _], ^balances, _} = run.(false)
    assert first["reason"] == control["reason"]
    [attempt] = first["attitude_assessment"]["attempts"]

    assert %{"rule_id" => "battery_reserve", "phase" => "activity", "upper_energy_wh" => energy} =
             attempt["route_screen"]

    assert energy < 1
    [full] = control["attitude_assessment"]["attempts"]
    assert full["resource_checks"]["status"] == "violated"
  end

  defmodule UnknownActivity do
    def id, do: "mission_analysis.path_check.unknown_activity"
    def prepare(_, _, _), do: {:ok, nil, %{}}

    def evaluate(_, _, mode, _) do
      status = if mode["name"] == "recovery", do: :supported, else: :unknown
      {:ok, Path.Result.build([%Path.CheckResult{id: "visibility", status: status}], %{})}
    end
  end

  defp recorder_trial(initial, limit, screens, guard \\ Guard) do
    config = %{
      "capacity_bit" => 100,
      "initial_bit" => initial,
      "max_write_bit_s" => limit,
      "max_read_bit_s" => 1
    }

    modes =
      Map.new(@modes, fn {name, mode} ->
        {name, Map.put(mode, "data_rate_bit_s", if(name == "recovery", do: 0, else: 2))}
      end)

    options = %{global: true, checkpoints: false, screens: screens, guard: guard}

    assert {:ok, [], [_, _] = decisions, _, report} =
             run("recorder", Resource.DataStorage, config, modes, options)

    {decisions, report["resource_feasibility"]["model_evaluation_count"]}
  end

  test "recorder proofs reject the same starts as replay with fewer model evaluations" do
    for {initial, limit, rule} <- [
          {0, 1, "data_storage_write_rate"},
          {100, 2, "data_storage_capacity"}
        ] do
      {screened, charged} = recorder_trial(initial, limit, true)
      {replayed, full} = recorder_trial(initial, limit, false)
      assert is_integer(charged) and is_integer(full) and charged < full

      for {decision, control} <- Enum.zip(screened, replayed) do
        assert decision["reason"] == "planning_start_grid_infeasible"
        assert decision["reason"] == control["reason"]

        assert decision["attitude_assessment"]["status"] ==
                 control["attitude_assessment"]["status"]

        [attempt] = decision["attitude_assessment"]["attempts"]
        [other] = control["attitude_assessment"]["attempts"]
        assert attempt["route_screen"]["rule_id"] == rule
        assert other["resource_checks"]["status"] == "violated"
        assert attempt["reason_code"] == other["reason_code"]
      end
    end
  end

  test "an impossible recorder mode settles an otherwise unknown path" do
    {screened, _} = recorder_trial(0, 1, true, UnknownActivity)
    {replayed, _} = recorder_trial(0, 1, false, UnknownActivity)

    for {decision, control} <- Enum.zip(screened, replayed) do
      assert control["reason"] == "planning_feasibility_unknown"
      assert decision["reason"] == "planning_start_grid_infeasible"
      [attempt] = decision["attitude_assessment"]["attempts"]
      assert attempt["route_screen"]["rule_id"] == "data_storage_write_rate"
    end
  end

  defmodule ReturnGuard do
    def id, do: "mission_analysis.path_check.return_guard"
    def prepare(_, _, _), do: {:ok, nil, %{}}

    def evaluate(state, _, mode, _) do
      forbidden = mode["name"] == "recovery" and Epoch.to_seconds(state.epoch) == 36
      status = if forbidden, do: :violated, else: :supported
      {:ok, Path.Result.build([%Path.CheckResult{id: "return", status: status}], %{})}
    end
  end

  test "short retries reuse entry checks but still check the changed return and reserve" do
    modes = put_in(@modes, ["bad", "power_load_w"], 1439.999999)

    for guard <- [Guard, ReturnGuard] do
      trial = fn reuse ->
        options = %{global: true, checkpoints: true, screens: true, retry: reuse, guard: guard}

        Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
          run("battery", Resource.Battery, @battery, modes, options)
        end)
      end

      {{:ok, activities, decisions, balances, _}, counts} = trial.(true)
      assert counts["relay_acquisition_reused"] == 1
      assert counts["relay_incoming_path_reused"] == 1
      assert counts["incoming_path_checks"] == 1
      assert {{:ok, ^activities, ^decisions, ^balances, _}, control} = trial.(false)
      assert control["incoming_path_checks"] == 2
      assert [long, short] = decisions

      assert hd(long["attitude_assessment"]["attempts"])["reason_code"] ==
               "resource_feasibility_violated"

      if guard == Guard do
        assert short["reason"] == "selected"
      else
        assert hd(short["attitude_assessment"]["attempts"])["path_checks"]["terminal"]["status"] ==
                 "violated"
      end
    end
  end

  test "fixed-temperature electrical screening preserves full replay bookings" do
    alias Orbital.Astro.Environment.FixedEnvironment
    frame = Frame.new!(:quality_inertial, :synthetic, :synthetic)

    env =
      FixedEnvironment.new!(frame, Epoch.new!(0, :tai),
        starts_at_s: 0,
        ends_at_s: 100,
        sun_direction: {1, 0, 0},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0
      )

    scene =
      Orbital.Astro.SphericalScene.new!(
        Orbital.Foundation.CentralBody.new!(:synthetic, 1, equatorial_radius_km: 1),
        frame,
        :tai,
        {FixedEnvironment, env}
      )

    cell = %{
      "reference_k" => 301,
      "reference_w_m2" => 1361,
      "min_k" => 190,
      "max_k" => 405,
      "max_w_m2" => 1700,
      "il_a" => 0.53,
      "voc_v" => 2.72,
      "a_v" => 0.081,
      "series_ohm" => 0.08,
      "shunt_ohm" => 900,
      "alpha_il_a_k" => 0.00032,
      "beta_voc_v_k" => -0.006
    }

    channel = %{"kind" => "det_bus", "id" => "main", "bus_v" => 28, "conversion_efficiency" => 1}

    string = %{
      "channel" => "main",
      "count" => 1,
      "cells_per_group" => 8,
      "mask" => [1, 1],
      "harness_ohm" => 0.08,
      "blocking_v" => 0.35,
      "bypass_v" => 0.5,
      "temperature_k" => 301
    }

    g = %{
      "kind" => "solar_array",
      "electrical" => %{"cell" => cell, "channels" => [channel]},
      "panels" => [
        %{"id" => "wing", "area_m2" => 1, "normal_body" => [1, 0, 0], "strings" => [string]}
      ],
      "shadow_model" => "cylindrical_point_sun",
      "solar_irradiance_w_m2" => 1361
    }

    evaluate = fn screens ->
      options = %{global: true, checkpoints: true, screens: screens, scene: scene}

      Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
        run("battery", Resource.Battery, %{@battery | "generation" => g}, @modes, options)
      end)
    end

    assert {{:ok, [booking], _, balances, _}, counts} = evaluate.(true)
    assert booking["request_id"] == "good"
    assert Map.get(counts, "energy_screen_refused_count", 0) > 0
    assert {{:ok, [^booking], _, ^balances, _}, _} = evaluate.(false)
  end

  defp run(name, module, config, modes, options \\ %{}) do
    frame = Frame.new!(:quality_inertial, :synthetic, :synthetic)
    state = fn t -> StateVector.new!({2000, 0, 0}, {0, 0, 0}, Epoch.new!(t, :tai), frame) end

    asset =
      Asset.new!(
        "asset",
        %Trajectory{scenario_id: "repair", states: [state.(0), state.(100)], assumptions: %{}},
        %{Model => %{"allowed" => ["bad", "good"]}},
        %{}
      )

    requests =
      for {id, angle, priority} <- [{"bad", 30, 2}, {"good", 0, 1}] do
        start =
          if options[:sequential] == true and id == "good",
            do: 60,
            else: Map.get(options, :first_start, 25)

        Request.new!(id, Model, %{id: id},
          activity_type: "service",
          starts_at_s: start,
          ends_at_s: start + 10,
          duration_s: 10,
          time_scale: :tai,
          value: priority,
          parameters: %{"angle_deg" => angle},
          resource_costs: %{}
        )
      end

    path =
      Path.Policy.new!(
        %{
          "asset" => %{
            activity_modes: %{"bad" => "bad", "good" => "good"},
            transition_mode: "recovery",
            modes: modes,
            rules: [%{id: "clear", module: options[:guard] || Guard, configuration: %{}}]
          }
        },
        compact_replay: true,
        sample_steps_s: [2, 1],
        max_evaluations: 10000,
        max_samples_per_segment: 1000
      )

    models =
      [%{id: name, module: module, configuration: config, exclusive_cost_keys: []}] ++
        Map.get(options, :extra, [])

    resources =
      Resource.Policy.new!(
        %{
          "asset" => models
        },
        compact_replay: true,
        sample_steps_s: [2, 1],
        max_intervals_per_asset: 1000,
        max_evaluations: 20000
      )

    limits = %{
      max_rate_deg_s: 10,
      max_accel_deg_s2: 5,
      settling_s: 1,
      initial: %{
        epoch: Epoch.new!(0, :tai),
        frame: frame,
        quaternion: {1, 0, 0, 0},
        angular_velocity_deg_s: {0, 0, 0}
      },
      pointing_configurations: %{Model => %{}}
    }

    limits =
      if Enum.any?(models, &(&1.module == Resource.ReactionWheels)) or options[:rigid] == true,
        do:
          Map.put(limits, :rigid_body, %{
            inertia_tensor_kg_m2: [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
            max_body_torque_nm: [5, 5, 5]
          }),
        else: limits

    limits =
      if options[:global] do
        Map.put(limits, :wait_policy, %{
          "hold_mode" => "recovery",
          "initial_mode" => "recovery",
          "switch_mode" => "recovery",
          "entry_s" => 1,
          "exit_s" => 1,
          "minimum_dwell_s" => 1,
          "park_minimum_dwell_s" => 1,
          "park_quaternion_wxyz" => [1, 0, 0, 0]
        })
      else
        limits
      end

    horizon = %{
      start: Epoch.new!(0, :tai),
      stop: Epoch.new!(100, :tai),
      terminals: %{"asset" => %{frame: frame, quaternion: {1, 0, 0, 0}, mode: "recovery"}}
    }

    policy =
      Attitude.Policy.new!(%{"asset" => limits},
        profile_step_s: 1,
        derivative_step_s: 0.1,
        search_step_s: 1,
        max_candidate_starts: 1,
        max_evaluations: 20000,
        path_constraints: path,
        resources: resources,
        horizon: horizon
      )

    state_at = fn _, t -> {:ok, state.(t)} end

    ref =
      WindowRefinement.new!(
        state_at: state_at,
        tracking_lookback_s: 1,
        time_tolerance_s: 0.01,
        max_extra_evaluations: 128
      )

    sessions =
      Map.new(requests, fn r ->
        {:ok, session, _} = Model.prepare(r, %{"allowed" => ["bad", "good"]}, nil)
        {{asset.id, r.id}, session}
      end)

    {:ok, runtime} =
      Attitude.Evaluator.prepare([asset], requests, sessions, policy, options[:scene])

    sites = Map.new(requests, &{&1.id, %{"demand_s" => 10, "priority" => &1.value}})

    windows =
      for r <- requests,
          do: %{
            "asset_id" => asset.id,
            "id" => r.id,
            "request_id" => r.id,
            "starts_at_s" => r.starts_at_s,
            "ends_at_s" => r.ends_at_s
          }

    if options[:global] do
      runtime =
        runtime
        |> put_in([:initial_cache, :route_screens], options.screens)
        |> put_in([:initial_cache, :energy_screen], options.screens)
        |> put_in([:initial_cache, :battery_checkpoints], options.checkpoints)

      runtime =
        if options[:retry],
          do: put_in(runtime, [:initial_cache, :relay_retry], %{}),
          else: runtime

      windows =
        if Map.has_key?(options, :retry) do
          first = Map.put(hd(windows), :fixed_session, true)
          [Map.update!(first, "ends_at_s", &(&1 + 10)), first]
        else
          windows
        end

      Attitude.Evaluator.evaluate(runtime, windows, ref, 0, state_at, [], true)
    else
      VerifiedRoute.run(
        asset,
        windows,
        runtime,
        Map.merge(options, %{sites: sites, site_change_s: 0}),
        0,
        &Attitude.Evaluator.screen_slots(runtime, asset, &1, state_at),
        fn bookings, _ ->
          result = Attitude.Evaluator.replay_bookings(runtime, bookings, ref, 0, state_at)
          if flag = options[:obsolete], do: :atomics.put(flag, 1, 1)
          result
        end,
        &{:ok, &1}
      )
    end
  end
end
