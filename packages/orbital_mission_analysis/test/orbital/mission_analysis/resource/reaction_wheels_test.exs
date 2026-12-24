defmodule Orbital.MissionAnalysis.Resource.ReactionWheelsTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.ReactionWheels, as: Wheels
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V

  defp config,
    do: %{
      "wheel_axes_body" => [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
      "inertia_tensor_kg_m2" => [[2, 0, 0], [0, 3, 0], [0, 0, 4]],
      "initial_momentum_nms" => [0, 0, 0],
      "momentum_capacity_nms" => [10, 10, 10],
      "max_motor_torque_nm" => [1, 1, 1],
      "disturbance_torque_body_nm" => [0, 0, 0.02],
      "max_unload_torque_body_nm" => [0, 0, 0.06],
      "unload_modes" => %{"dump" => %{"external_torque_body_nm" => [0, 0, -0.055]}}
    }

  defp session(c), do: elem(Wheels.prepare(nil, nil, c), 1)

  defp pose(q \\ {1, 0, 0, 0}, w \\ [0, 0, 0]),
    do: %{
      "epoch_s" => 0,
      "quaternion_wxyz" => Tuple.to_list(q),
      "angular_velocity_inertial_deg_s" => w,
      "angular_acceleration_inertial_deg_s2" => [0, 0, 0]
    }

  defp input(p),
    do: %{
      kinematics_start: p,
      kinematics_mid: p,
      kinematics_end: p,
      phase: "hold",
      activity_type: nil,
      mode: %{"name" => "idle", "parameters" => %{}}
    }

  defp failed(r, id), do: Enum.any?(r.checks, &(&1.id == id and &1.status == :violated))

  test "the schedule summary omits roundoff and preserves raw timing differences" do
    alias Orbital.MissionAnalysis.Attitude.Timeline
    policy = %{assets: %{"sat" => %{agility: %{}}}}

    plans =
      for delta <- [-7.105427357601002e-15, 3.552713678800501e-15, -0.112] do
        %{"asset_id" => "sat", "wheel_timing" => %{"duration_change_s" => delta}}
      end

    report = %{"horizon_coverage" => %{"assets" => %{}}, "transitions" => plans}
    summary = Timeline.summarize(report, policy)
    assert [%{"duration_change_s" => -0.112}] = summary["wheel_timing_changes"]
    assert summary["transitions"] === plans
  end

  test "prefix reuse accounts for an earlier unload even with the same predecessor" do
    alias Orbital.Attitude.Motion.Agility
    alias Orbital.MissionAnalysis.Attitude.Timeline

    model =
      Agility.new(session(config())) |> Map.merge(%{dependent: true, initial_total: {0, 0, 0}})

    initial = %{
      epoch: Orbital.Foundation.Epoch.new!(0, :utc),
      quaternion: {1, 0, 0, 0},
      angular_velocity_deg_s: {0, 0, 0}
    }

    limits = %{
      agility: model,
      initial: initial,
      max_rate_deg_s: 2,
      max_accel_deg_s2: 1,
      settling_s: 0
    }

    path = %{
      activity_modes: %{"a" => "dump"},
      modes: %{"dump" => %{"momentum_unloading" => true}}
    }

    policy = %{assets: %{"sat" => limits}, path_constraints: %{assets: %{"sat" => path}}}

    [first, last] =
      for {id, t} <- [{"a", 10}, {"b", 30}] do
        profile =
          for time <- [t, t + 10],
              do: Map.merge(pose(), %{"epoch_s" => time, "rate_deg_s" => 0, "accel_deg_s2" => 0})

        %{"request_id" => id, "type" => "service", "attitude_profile" => profile}
      end

    {{:ok, _}, cache} = Timeline.cached_prefix([first], policy, "sat", %{})
    {{:ok, before}, cache} = Timeline.cached_prefix([first, last], policy, "sat", cache)
    assert {:ok, before} == Timeline.prefix([first, last], policy, "sat")
    changed = [%{first | "type" => "momentum_unload"}, last]
    {{:ok, after_dump}, _} = Timeline.cached_prefix(changed, policy, "sat", cache)
    assert {:ok, after_dump} == Timeline.prefix(changed, policy, "sat")
    assert_in_delta elem(before.momentum, 2) - elem(after_dump.momentum, 2), 0.55, 1.0e-12
  end

  test "a missing mode cannot add unloading impulse to the disturbance" do
    hardware = session(config())

    policy = %{
      assets: %{"sat" => %{agility: %{hardware: hardware, dependent: true}}},
      path_constraints: nil
    }

    plan = %{"wheel_timing" => %{"final_total_inertial_nms" => [0, 0, 0]}}

    for type <- ["service", "momentum_unload"] do
      a = %{
        "request_id" => "request",
        "type" => type,
        "attitude_profile" => [pose(), %{pose() | "epoch_s" => 10}]
      }

      point = Orbital.MissionAnalysis.Attitude.Timeline.finish(plan, a, policy, "sat")
      assert point.momentum == {0, 0, 0.2}
    end
  end

  test "zero momentum slew time follows wheel momentum and torque, with optional headroom" do
    alias Orbital.Attitude.Motion

    config =
      Map.merge(config(), %{
        "momentum_capacity_nms" => [0.2, 0.2, 0.2],
        "disturbance_torque_body_nm" => [0, 0, 0],
        "torque_headroom_fraction" => 0.5
      })

    model = Motion.Agility.new(session(config))
    limits = %{max_rate_deg_s: 100, max_accel_deg_s2: 100, settling_s: 0, agility: model}
    s = pose()

    for {axis, inertia} <- [{{1, 0, 0}, 2}, {{0, 0, 1}, 4}], radians <- [0.001, 0.5] do
      d = %{
        s
        | "epoch_s" => 100,
          "quaternion_wxyz" =>
            Tuple.to_list(Q.increment(V.scale(axis, radians * 180 / :math.pi())))
      }

      {:ok, plan} = Motion.transition(s, d, limits)
      v = 0.2 / inertia
      a = 0.5 / inertia

      expected =
        if radians <= v * v / a, do: 2 * :math.sqrt(radians / a), else: radians / v + v / a

      assert_in_delta plan["required_s"], expected, 1.0e-11
      evidence = plan["wheel_timing"]["slew"]
      wheel = if inertia == 2, do: 1, else: 3
      assert evidence["rate_binding"] == "wheel_momentum:#{wheel}"
      assert evidence["acceleration_binding"] == "motor_torque:#{wheel}"
    end
  end

  test "brake and tracking ramp resolve their own body axes and reject an excessive endpoint rate" do
    alias Orbital.Attitude.Motion

    hardware =
      session(
        Map.merge(config(), %{
          "momentum_capacity_nms" => [0.2, 0.2, 0.2],
          "disturbance_torque_body_nm" => [0, 0, 0],
          "max_motor_torque_nm" => [0.01, 0.02, 0.04]
        })
      )

    limits = %{
      agility: Motion.Agility.new(hardware),
      max_rate_deg_s: 100,
      max_accel_deg_s2: 100,
      settling_s: 1
    }

    s = pose({1, 0, 0, 0}, [1, 0, 0])
    # A 90 degree turn about Z makes inertial X equal to destination body -Y.
    d = %{pose(Q.increment({0, 0, 90}), [1, 0, 0]) | "epoch_s" => 300}
    {:ok, plan} = Motion.transition(s, d, limits)
    evidence = plan["wheel_timing"]
    assert evidence["brake"]["acceleration_binding"] == "motor_torque:1"
    assert evidence["ramp_to_tracking"]["acceleration_binding"] == "motor_torque:2"
    assert plan["terminal_orientation_residual_deg"] < 1.0e-9
    assert plan["terminal_rate_residual_deg_s"] < 1.0e-9

    assert {:infeasible, %{"reason" => "endpoint_momentum_exceeds_capacity"}} =
             Motion.transition(s, %{d | "angular_velocity_inertial_deg_s" => [10, 0, 0]}, limits)
  end

  test "seeded off-axis slews on a tilted triad pass wheel momentum and torque checks throughout" do
    alias Orbital.Attitude.Motion
    :rand.seed(:exsss, {13, 40, 71})

    for _ <- 1..8 do
      mount = Q.increment({31, -18, :rand.uniform() * 180})

      axes =
        Enum.map([{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], &(Q.rotate(mount, &1) |> Tuple.to_list()))

      hardware =
        session(
          Map.merge(config(), %{
            "wheel_axes_body" => axes,
            "disturbance_torque_body_nm" => [0, 0, 0],
            "momentum_capacity_nms" => [0.1, 0.12, 0.18],
            "max_motor_torque_nm" => [0.01, 0.03, 0.04]
          })
        )

      limits = %{
        agility: Motion.Agility.new(hardware),
        max_rate_deg_s: 100,
        max_accel_deg_s2: 100,
        settling_s: 0
      }

      s = pose()

      dest = %{
        s
        | "epoch_s" => 200,
          "quaternion_wxyz" => Tuple.to_list(Q.increment({:rand.uniform() * 35, 28, -50}))
      }

      assert {:ok, plan} = Motion.transition(s, dest, limits)
      assert plan["terminal_orientation_residual_deg"] < 1.0e-10

      Enum.reduce(plan["phases"], Wheels.initial(hardware), fn phase, state ->
        dt = (phase["ends_after_s"] - phase["starts_after_s"]) / 100

        if dt > 0 do
          # Reconstruct wheel momentum from attitude differences alone. Its
          # first difference gives average motor torque over each interior pair.
          momenta =
            for i <- 0..99 do
              left = Motion.phase_at(phase, i * dt).quaternion
              right = Motion.phase_at(phase, (i + 1) * dt).quaternion

              {x, y, z} =
                Q.rotate(Q.inverse(left), Q.delta(left, right))
                |> V.scale(:math.pi() / (180 * dt))

              for axis <- hardware.axes, do: -V.dot(axis, {2 * x, 3 * y, 4 * z})
            end

          for [a, b] <- Enum.chunk_every(momenta, 2, 1, :discard), i <- 0..2 do
            assert abs(Enum.at(b, i)) <= elem(hardware.capacity, i) + 1.0e-9
            assert abs(Enum.at(b, i) - Enum.at(a, i)) / dt <= elem(hardware.motor, i) + 1.0e-8
          end
        end

        Enum.reduce(0..99, state, fn i, state ->
          at = fn n ->
            k = Motion.phase_at(phase, n * dt)

            %{
              "quaternion_wxyz" => Tuple.to_list(k.quaternion),
              "angular_velocity_inertial_deg_s" => Tuple.to_list(k.angular_velocity_deg_s),
              "angular_acceleration_inertial_deg_s2" =>
                Tuple.to_list(k.angular_acceleration_deg_s2)
            }
          end

          one = %{input(at.(i)) | kinematics_mid: at.(i + 0.5), kinematics_end: at.(i + 1)}
          {:ok, next, result} = Wheels.step(state, one, dt, hardware)
          assert Enum.all?(result.checks, &(&1.status == :supported))
          next
        end)
      end)
    end
  end

  test "constant disturbance accumulates signed rotor momentum independently of zero body momentum" do
    s = session(config())
    state = Wheels.initial(s)
    assert {:ok, next, r} = Wheels.step(state, input(pose()), 10, s)
    assert_in_delta elem(Wheels.vector(next), 2), 0.2, 1.0e-12
    assert_in_delta Enum.at(r.metrics["motor_torque_mid_nm"], 2), 0.02, 1.0e-12
    assert Enum.all?(r.checks, &(&1.status == :supported))
  end

  test "external unload torque changes momentum continuously rather than resetting it" do
    s = session(Map.put(config(), "initial_momentum_nms", [0, 0, 0.4]))

    i = %{
      input(pose())
      | phase: "activity",
        activity_type: "momentum_unload",
        mode: %{"name" => "dump", "parameters" => %{"momentum_unloading" => true}}
    }

    assert {:ok, next, r} = Wheels.step(Wheels.initial(s), i, 20, s)
    assert_in_delta elem(Wheels.vector(next), 2), -0.3, 1.0e-12
    assert_in_delta Enum.at(r.metrics["motor_torque_mid_nm"], 2), -0.035, 1.0e-12
    moving = %{i | kinematics_mid: pose({1, 0, 0, 0}, [0, 0, 1])}
    assert {:ok, _, bad} = Wheels.step(Wheels.initial(s), moving, 20, s)
    assert failed(bad, "unload_stationary_body")

    assert {:ok, _, missing} =
             Wheels.step(
               Wheels.initial(s),
               %{i | mode: %{"name" => "idle", "parameters" => %{}}},
               20,
               s
             )

    assert failed(missing, "unload_mode_declared")
  end

  test "zero external torque conserves total inertial momentum while rotor components rotate in body axes" do
    c =
      config()
      |> Map.put("disturbance_torque_body_nm", [0, 0, 0])
      |> Map.put("initial_momentum_nms", [0.1, 0.2, 0.3])

    s = session(c)

    i =
      input(pose({1, 0, 0, 0}, [0, 0, 90]))
      |> Map.put(:kinematics_mid, pose(Q.increment({0, 0, 45}), [0, 0, 90]))
      |> Map.put(:kinematics_end, pose(Q.increment({0, 0, 90}), [0, 0, 90]))

    assert {:ok, next, r} = Wheels.step(Wheels.initial(s), i, 1, s)

    for {a, b} <- Enum.zip(Tuple.to_list(Wheels.vector(next)), [0.2, -0.1, 0.3]),
        do: assert_in_delta(a, b, 1.0e-12)

    expected = {0.1, 0.2, 0.3 + 4 * :math.pi() / 2}
    actual = r.metrics["total_inertial_angular_momentum_nms"] |> List.to_tuple()
    assert V.norm(V.subtract(actual, expected)) < 1.0e-12
  end

  test "motor torque includes stored-wheel gyroscopic coupling and checks initial overcapacity" do
    c =
      config()
      |> Map.put("disturbance_torque_body_nm", [0, 0, 0])
      |> Map.put("initial_momentum_nms", [0.5, 0.1, 0.3])
      |> Map.put("max_motor_torque_nm", [1, 1, 0.5])

    s = session(c)
    p = pose({1, 0, 0, 0}, [180 / :math.pi(), 180 / :math.pi(), 0])
    assert {:ok, _, r} = Wheels.step(Wheels.initial(s), input(p), 0, s)

    for {a, b} <- Enum.zip(r.metrics["motor_torque_mid_nm"], [-0.3, 0.3, -0.6]),
        do: assert_in_delta(a, b, 1.0e-12)

    assert failed(r, "wheel_3_motor_torque")
    s = session(Map.put(c, "momentum_capacity_nms", [0.4, 10, 10]))
    assert {:ok, _, r} = Wheels.step(Wheels.initial(s), input(p), 0, s)
    assert failed(r, "wheel_1_momentum")
  end

  test "allocation respects explicit signed/permuted wheel axes and rejects unsupported arrays" do
    c = Map.put(config(), "wheel_axes_body", [[0, 0, -1], [1, 0, 0], [0, 1, 0]])
    s = session(c)
    assert {:ok, next, _} = Wheels.step(Wheels.initial(s), input(pose()), 10, s)
    assert_in_delta elem(Wheels.vector(next), 0), -0.2, 1.0e-12

    for bad <- [
          Map.put(c, "wheel_axes_body", [[1, 0, 0], [1, 0, 0], [0, 0, 1]]),
          Map.put(c, "wheel_axes_body", [[1, 0, 0], [0, 1, 0]]),
          Map.put(c, "initial_momentum_nms", [0, 0]),
          put_in(c, ["unload_modes", "dump", "external_torque_body_nm"], [0, 0, -1])
        ] do
      assert_raise ArgumentError, fn -> session(bad) end
    end

    assert {:ok, _, r} = Wheels.step(Wheels.initial(s), %{}, 1, s)
    assert hd(r.checks).status == :unknown
  end
end
