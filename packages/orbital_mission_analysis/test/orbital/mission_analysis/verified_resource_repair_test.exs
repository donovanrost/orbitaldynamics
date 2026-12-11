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
    "frame" => "body_principal_axes",
    "wheel_axes_body" => [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
    "principal_moments_kg_m2" => [1, 1, 1],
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
        start = if options[:sequential] == true and id == "good", do: 60, else: 25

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
            rules: [%{id: "clear", module: Guard, configuration: %{}}]
          }
        },
        compact_replay: true,
        sample_steps_s: [2, 1],
        max_evaluations: 10000,
        max_samples_per_segment: 1000
      )

    resources =
      Resource.Policy.new!(
        %{
          "asset" => [%{id: name, module: module, configuration: config, exclusive_cost_keys: []}]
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
      if module == Resource.ReactionWheels,
        do:
          Map.put(limits, :rigid_body, %{
            frame: :body_principal_axes,
            principal_moments_kg_m2: [1, 1, 1],
            max_body_torque_nm: [5, 5, 5]
          }),
        else: limits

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

    {:ok, runtime} = Attitude.Evaluator.prepare([asset], requests, sessions, policy, nil)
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

    VerifiedRoute.run(
      asset,
      windows,
      runtime,
      Map.merge(options, %{sites: sites, site_change_s: 0}),
      0,
      &Attitude.Evaluator.screen_slots(runtime, asset, &1, state_at),
      &Attitude.Evaluator.replay_bookings(runtime, &1, ref, 0, state_at),
      &{:ok, &1}
    )
  end
end
