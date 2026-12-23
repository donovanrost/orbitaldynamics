defmodule Orbital.Attitude.WheelTimingTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{Dynamics, Motion, Profile}
  alias Motion.{Agility, Allocation, Inertia}
  alias Dynamics.{Model, Result}
  alias Orbital.Foundation.{Epoch, Frame, Quaternion, Vector3}
  @axes [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]
  @zero {0, 0, 0}
  @identity {1, 0, 0, 0}
  @frame Frame.earth_inertial_j2000()
  @source %{
    "epoch_s" => 0,
    "quaternion_wxyz" => [1, 0, 0, 0],
    "angular_velocity_inertial_deg_s" => [0, 0, 0]
  }

  defp hardware(h, bias \\ @zero) do
    axes = if tuple_size(h) == 3, do: @axes, else: @axes ++ [{0.6, 0.8, 0}]
    caps = Tuple.duplicate(0.2, length(axes))

    %{
      axes: axes,
      capacity: caps,
      motor: Tuple.duplicate(0.04, length(axes)),
      inertia: Inertia.new!(Inertia.diagonal([2, 3, 4])),
      initial: h,
      disturbance: bias,
      allocator: Allocation.prepare(axes, caps, "pseudoinverse"),
      momentum_headroom_fraction: 0.0,
      torque_headroom_fraction: 0.0
    }
  end

  defp plan(s, rotation \\ {0, 0, 90}, gap \\ 100) do
    dest = %{
      @source
      | "epoch_s" => gap,
        "quaternion_wxyz" => Tuple.to_list(Quaternion.increment(rotation))
    }

    Motion.transition(@source, dest, %{
      max_rate_deg_s: 20,
      max_accel_deg_s2: 10,
      settling_s: 3,
      agility: Agility.new(s)
    })
  end

  test "signed speed headroom, gyro-only row and conservative refusal" do
    for z <- [-0.1, 0, 0.1] do
      {:ok, p} = plan(hardware({0, 0, z}))
      v = (0.2 + z) / 4
      assert_in_delta p["required_s"], :math.pi() / (2 * v) + v / 0.01 + 3, 1.0e-11

      assert_in_delta p["wheel_timing"]["duration_change_s"],
                      p["required_s"] - (:math.pi() / 0.1 + 8),
                      1.0e-11
    end

    s = %{hardware({0.15, 0, 0}) | motor: {0.04, 0.003, 0.04}}
    {:ok, p} = plan(s)
    assert_in_delta p["peak_rate_deg_s"], 0.02 * 180 / :math.pi(), 1.0e-11
    assert p["wheel_timing"]["slew"]["rate_binding"] == "motor_torque:2"

    assert {:infeasible, %{"reason" => "wheel_envelope_exceeded"}} =
             plan(hardware({0.16, 0.16, 0}))

    assert {:infeasible, %{"reason" => "endpoint_momentum_exceeds_capacity"}} =
             plan(hardware({0.16, 0.16, 0}), {0, 0, 45})

    assert {:infeasible, %{"reason" => "wheel_envelope_exceeded"}} =
             plan(hardware({0, 0, 0.19}, {0, 0, -0.001}))

    {:ok, hold} = plan(hardware({0, 0, 0.19}, {0, 0, -0.001}), @zero)
    assert_in_delta List.last(hold["wheel_timing"]["final_wheel_momentum_nms"]), 0.09, 1.0e-12
  end

  test "a propagated state can seed the next transition" do
    wheels = for axis <- @axes, do: [axis: axis, max_torque_nm: 0.04, capacity_nms: 0.2]
    model = Model.new!(inertia_tensor_kg_m2: Inertia.diagonal([2, 3, 4]), wheels: wheels)

    initial = %{
      frame: @frame,
      epoch: Epoch.new!(0, :utc),
      quaternion: @identity,
      angular_velocity_deg_s: @zero,
      wheel_momentum_nms: [0, 0, -0.1]
    }

    {:ok, r} = Dynamics.propagate(model, initial, duration_s: 1)
    m = Model.agility!(model, r.final_state.wheel_momentum_nms)
    assert {:ok, p} = plan(m.hardware)
    assert_in_delta p["peak_rate_deg_s"], 0.025 * 180 / :math.pi(), 1.0e-12
    assert_raise ArgumentError, fn -> Model.agility!(model, [0, 0]) end
    assert_raise ArgumentError, fn -> Model.agility!(model, [0, 0, 0.21]) end
  end

  test "park legs share one impulse budget and integrate only the executed clock" do
    s = hardware({0, 0, -0.05}, {0, 0, 1.0e-5})

    wait = %{
      "hold_mode" => "idle",
      "initial_mode" => "active",
      "switch_mode" => "switch",
      "entry_s" => 2,
      "exit_s" => 3,
      "minimum_dwell_s" => 5,
      "park_minimum_dwell_s" => 10,
      "park_quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, 30}))
    }

    dest = %{
      @source
      | "epoch_s" => 150,
        "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, 60}))
    }

    limits = %{
      max_rate_deg_s: 20,
      max_accel_deg_s2: 10,
      settling_s: 3,
      agility: Agility.new(s),
      wait_policy: wait
    }

    {:ok, p} = Motion.transition(@source, dest, limits)
    assert p["hold_placement"] == "parked"
    t = p["wheel_timing"]
    assert_in_delta List.last(t["final_total_inertial_nms"]), -0.0485, 1.0e-12
    assert_in_delta t["gap_impulse_bound_nms"], 0.0015, 1.0e-12

    assert_in_delta t["zero_momentum_required_s"],
                    t["to_park"]["zero_momentum_required_s"] +
                      t["from_park"]["zero_momentum_required_s"] + 5,
                    1.0e-12

    assert Enum.min(t["momentum_margin_nms"]) >= -1.0e-12
    assert Enum.min(t["torque_margin_nm"]) >= -1.0e-12
  end

  test "a committed prefix advances bias before sizing the free tail" do
    s = hardware({0, 0, -0.05}, {0, 0, 1.0e-5})
    {:ok, p} = plan(s)

    record = %{
      "source_plan" => p,
      "starts_at_s" => 0,
      "ends_at_s" => 20,
      "strict" => true,
      "mode" => "idle"
    }

    limits = %{
      max_rate_deg_s: 20,
      max_accel_deg_s2: 10,
      settling_s: 3,
      agility: Agility.new(s),
      saved_motion: %{"committed" => record, "terminal" => :null, "acquisitions" => %{}}
    }

    dest = %{
      @source
      | "epoch_s" => 120,
        "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, 60}))
    }

    {:ok, revised} = Motion.acquire(@source, dest, limits, "new")
    assert hd(revised["phases"])["source_phase"]["phase"]["kind"] == "hold"
    t = revised["wheel_timing"]
    assert_in_delta List.last(t["resized_tail"]["initial_wheel_momentum_nms"]), -0.0498, 1.0e-12
    assert_in_delta List.last(t["final_wheel_momentum_nms"]), -0.0488, 1.0e-12
    assert_in_delta t["duration_change_s"], t["resized_tail"]["duration_change_s"], 1.0e-12
  end

  test "zero total momentum preserves the scalar phase clock when wheel caps do not bind" do
    for {axes, law} <- [
          {@axes, "pseudoinverse"},
          {@axes ++ [{0.6, 0.8, 0}], "pseudoinverse"},
          {@axes ++ [{0.6, 0.8, 0}], "minimax"}
        ] do
      n = length(axes)
      s = hardware(Tuple.duplicate(0, n))
      s = %{s | axes: axes, allocator: Allocation.prepare(axes, s.capacity, law)}
      limits = %{max_rate_deg_s: 1, max_accel_deg_s2: 0.1, settling_s: 3}

      dest = %{
        @source
        | "epoch_s" => 150,
          "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({20, 30, 40}))
      }

      {:ok, baseline} = Motion.transition(@source, dest, limits)
      {:ok, p} = Motion.transition(@source, dest, Map.put(limits, :agility, Agility.new(s)))
      assert p["phases"] === baseline["phases"]
      assert p["required_s"] === baseline["required_s"]
      assert p["wheel_timing"]["duration_change_s"] == 0
      refute Map.has_key?(baseline, "wheel_timing")
    end
  end

  defp track(s, p) do
    wheels = for axis <- s.axes, do: [axis: axis, max_torque_nm: 0.04, capacity_nms: 0.2]

    m =
      Model.new!(
        inertia_tensor_kg_m2: Inertia.list(s.inertia),
        wheels: wheels,
        bias_nm: s.disturbance
      )

    initial = %{
      frame: @frame,
      epoch: Epoch.new!(0, :utc),
      quaternion: @identity,
      angular_velocity_deg_s: @zero,
      wheel_momentum_nms: Tuple.to_list(s.initial)
    }

    profile = Profile.new!(@frame, :utc, [Profile.motion(p)])

    {:ok, r} =
      Dynamics.propagate(m, initial,
        duration_s: p["available_s"],
        step_s: 1,
        tick_s: 0.005,
        tracking: [profile: profile, sources: %{}, omega_n: 8, zeta: 1]
      )

    r
  end

  test "controlled tracking conserves impulse and reaches the predicted rotor state" do
    for h <- [{0.01, -0.02, -0.05}, {0.01, -0.02, -0.05, 0.03}] do
      s = %{
        hardware(h, {0.000001, -0.000002, 0.000003})
        | momentum_headroom_fraction: 0.1,
          torque_headroom_fraction: 0.15
      }

      {:ok, p} = plan(s, {18, -22, 68})
      r = track(s, p)
      t = p["wheel_timing"]
      last = Result.at(r, r.count - 1)

      dl =
        Vector3.norm(
          Vector3.subtract(
            last.momentum_inertial_nms,
            List.to_tuple(t["final_total_inertial_nms"])
          )
        )

      dh =
        Enum.max(
          Enum.zip_with(last.wheel_momentum_nms, t["final_wheel_momentum_nms"], &abs(&1 - &2))
        )

      assert r.summary.max_momentum_residual_nms < 1.0e-11
      assert dl < 1.0e-9
      assert dh < 2.0e-6

      for w <- r.summary.wheels,
          do: assert(elem(w.momentum, 0) + elem(w.torque, 0) + elem(w.envelope, 0) == 0)
    end

    {:ok, fast} = plan(hardware(@zero))
    forced = track(hardware({0, 0, -0.1}), fast)
    assert elem(List.last(forced.summary.wheels).momentum, 0) > 0
  end
end
