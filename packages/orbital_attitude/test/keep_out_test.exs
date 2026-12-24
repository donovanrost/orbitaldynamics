Code.require_file("../dev/keep_out_truth.exs", __DIR__)

defmodule Orbital.Attitude.KeepOutTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{Motion, Profile}
  alias Motion.{Agility, Allocation, Inertia, KeepOut, RigidBody}
  alias Orbital.Foundation.Quaternion, as: Q
  @base %{max_rate_deg_s: 4, max_accel_deg_s2: 1, settling_s: 1}
  @cone %{id: "sensor", axis: {1, 0, 0}, reference: {1, 0, 0}, low: 10, high: 180}
  @wait %{
    "hold_mode" => "idle",
    "initial_mode" => "active",
    "switch_mode" => "switch",
    "entry_s" => 2,
    "exit_s" => 3,
    "minimum_dwell_s" => 5,
    "park_minimum_dwell_s" => 10,
    "park_quaternion_wxyz" => Tuple.to_list(Q.increment({0, 0, 40}))
  }
  defp pose(deg, t, z \\ 0),
    do: %{
      "epoch_s" => t,
      "quaternion_wxyz" => Tuple.to_list(Q.increment({0, 0, deg})),
      "angular_velocity_inertial_deg_s" => [0, 0, z]
    }

  defp limits(c \\ @cone), do: Map.put(@base, :keep_out, KeepOut.new!([c]))

  test "both sides of the envelope and a large cap, independently integrated" do
    for {c, angle, count} <- [
          {@cone, 45, 2},
          {%{@cone | low: 66}, 70, 3},
          {%{@cone | low: 0, high: 170, reference: {-1, 0, 0}}, 45, 2}
        ] do
      {:ok, p} = Motion.transition(pose(-angle, 0), pose(angle, 150), limits(c))
      assert [%{"leg_count" => ^count}] = p["keep_out"]["routes"]
      assert p["eigenaxis_angle_deg"] < p["slew_angle_deg"]
      assert KeepOutTruth.verify(p, [c]) + 1.0e-8 >= p["keep_out"]["clearance_deg"]["sensor"]
    end
  end

  test "via stops survive AEM exchange and closed-loop tracking" do
    alias Orbital.Attitude.{Aem, Dynamics}
    alias Orbital.Foundation.{Epoch, Frame}
    {:ok, p} = Motion.transition(pose(-70, 0), pose(70, 90), limits(%{@cone | low: 66}))
    frame = Frame.earth_inertial_j2000()
    profile = Profile.new!(frame, :utc, [Profile.motion(p)])

    assert {:ok, bytes} =
             Aem.export(profile, %{},
               step_s: 0.5,
               object_id: "1999-001A",
               object_name: "TEST",
               originator: "TEST",
               creation_date: "2000-001T12:00:00"
             )

    assert {:ok, decoded} = Aem.decode(bytes)

    assert length(decoded.segments) ==
             Enum.count(p["phases"], &(&1["ends_after_s"] > &1["starts_after_s"]))

    for phase <- p["phases"], phase["kind"] == "slew_decelerate" do
      t = phase["ends_after_s"]
      {:ok, expected} = Profile.reference(profile, %{}, t)
      {:ok, actual} = Profile.evaluate(decoded, %{}, t)
      assert Q.distance_deg(expected.quaternion, actual.quaternion) < 1.0e-8
      assert Orbital.Foundation.Vector3.norm(actual.angular_velocity_deg_s) < 1.0e-8
    end

    hardware =
      Dynamics.Model.new!(
        inertia_tensor_kg_m2: Inertia.diagonal([2, 3, 4]),
        wheels:
          for(
            axis <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}],
            do: [axis: axis, max_torque_nm: 1, capacity_nms: 1]
          )
      )

    initial = %{
      frame: frame,
      epoch: Epoch.new!(0, :utc),
      quaternion: Q.increment({0, 0, -70}),
      angular_velocity_deg_s: {0, 0, 0},
      wheel_momentum_nms: [0, 0, 0]
    }

    assert {:ok, r} =
             Dynamics.propagate(hardware, initial,
               duration_s: 90,
               step_s: 1,
               tick_s: 0.005,
               tracking: [profile: profile, sources: %{}, omega_n: 8, zeta: 1]
             )

    assert Q.distance_deg(r.final_state.quaternion, Q.increment({0, 0, 70})) < 0.001
  end

  test "clear identity, endpoint, immutable brake, tight gap and missing bounds" do
    a = pose(-45, 0)
    b = pose(-20, 100)
    assert Motion.transition(a, b, limits()) === Motion.transition(a, b, @base)

    assert {:infeasible, %{"reason" => "endpoint_in_cone"}} =
             Motion.transition(a, pose(0, 100), limits())

    assert {:infeasible, %{"reason" => "brake_or_ramp_violates"}} =
             Motion.transition(pose(-12, 0, 4), b, limits())

    assert {:infeasible, %{"reason" => "no_detour_within_window"}} =
             Motion.transition(a, pose(45, 28), limits())

    bad = %{@cone | reference: fn _ -> :unknown end}

    assert {:infeasible, %{"reason" => "cone_provider_unknown"}} =
             Motion.transition(a, b, limits(bad))

    loose = %{@cone | reference: fn _ -> {:ok, {1, 0, 0}, 0, 0, 90} end}

    assert {:infeasible, %{"reason" => "keep_out_inconclusive"}} =
             Motion.transition(a, b, limits(loose))

    assert {:ok, %{"keep_out" => %{"status" => "deferred"}}} =
             Motion.transition(
               a,
               b,
               @base |> Map.put(:keep_out, KeepOut.new!([loose], inconclusive: :defer))
             )
  end

  test "moving target, nonzero endpoints, terminal and parked clocks" do
    c = %{
      @cone
      | reference: fn {a, b} ->
          {:ok, Q.rotate(Q.increment({0, 0, (a + b) * 0.01}), {1, 0, 0}), 0, 0, (b - a) * 0.01}
        end
    }

    for {layout, dest, wait} <- [
          {:before_slew, pose(70, 150, 1), @wait},
          {:before_slew, pose(-65, 150), @wait},
          {:terminal, pose(70, 150), @wait},
          {:before_slew, pose(70, 150, 1), nil}
        ] do
      {:ok, p} =
        Motion.transition(pose(-45, 0, 1), dest, Map.put(limits(c), :wait_policy, wait), layout)

      assert p["keep_out"]["status"] == "detoured"
      assert KeepOutTruth.verify(p, [c]) > 0

      if wait && layout == :before_slew,
        do: assert(p["hold_placement"] == "parked" and p["time_margin_s"] >= 10)
    end
  end

  test "a forbidden park retries the in-place layout" do
    wait = Map.put(@wait, "park_quaternion_wxyz", [1, 0, 0, 0])

    {:ok, p} =
      Motion.transition(pose(-45, 0), pose(-60, 150), Map.put(limits(), :wait_policy, wait))

    assert p["hold_placement"] == "in_place_standby"
    assert p["keep_out"]["park_fallback"] == "search_exhausted"
    KeepOutTruth.verify(p, [@cone])
  end

  test "a faster wheel-limited detour opens a dwell between adjacent switches" do
    axes = [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]
    caps = {1.0, 1.0, 0.001}

    hardware = %{
      axes: axes,
      capacity: caps,
      motor: {1, 1, 1},
      inertia: Inertia.new!(Inertia.diagonal([1, 1, 1])),
      initial: {0, 0, 0},
      disturbance: {0, 0, 0},
      allocator: Allocation.prepare(axes, caps, "pseudoinverse"),
      momentum_headroom_fraction: 0.0,
      torque_headroom_fraction: 0.0
    }

    l = Map.put(@base, :agility, Agility.new(hardware))

    wait =
      @wait
      |> Map.drop(~w(park_quaternion_wxyz park_minimum_dwell_s))
      |> Map.put("minimum_dwell_s", 0)

    a = pose(-45, 0)
    {:ok, fixed} = Motion.transition(a, pose(45, 5000), l)
    b = pose(45, fixed["required_s"] + 5)
    l = Map.put(l, :wait_policy, wait)
    {:ok, baseline} = Motion.transition(a, b, l)
    assert baseline["time_margin_s"] == 0
    {:ok, p} = Motion.transition(a, b, Map.put(l, :keep_out, KeepOut.new!([@cone])))
    assert p["time_margin_s"] > 0

    assert [
             _,
             %{"mode_window" => "enter"},
             %{"mode_window" => "dwell", "mode_name" => "idle"} = dwell,
             %{"mode_window" => "exit"} | _
           ] = p["phases"]

    assert_in_delta dwell["ends_after_s"] - dwell["starts_after_s"], p["time_margin_s"], 1.0e-9
    KeepOutTruth.verify(p, [@cone])
  end

  test "stored momentum, disturbance, per-leg allocation and rigid-body torque" do
    axes = [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}, {0.6, 0.8, 0}]
    caps = Tuple.duplicate(0.6, 4)
    inertia = Inertia.diagonal([2, 3, 4])

    for law <- ["pseudoinverse", "minimax"] do
      hardware = %{
        axes: axes,
        capacity: caps,
        motor: Tuple.duplicate(0.2, 4),
        inertia: Inertia.new!(inertia),
        initial: {0.01, 0.02, -0.03, 0.0},
        disturbance: {0, 0, 1.0e-6},
        allocator: Allocation.prepare(axes, caps, law),
        momentum_headroom_fraction: 0.0,
        torque_headroom_fraction: 0.0
      }

      rigid = RigidBody.new!(%{inertia_tensor_kg_m2: inertia, max_body_torque_nm: {1, 1, 1}})
      l = Map.merge(limits(), %{agility: Agility.new(hardware), rigid_body: rigid})
      {:ok, p} = Motion.transition(pose(-45, 0), pose(45, 150), l)
      assert p["rigid_body_torque"]["status"] == "supported"
      refute Map.has_key?(p["wheel_timing"], "slew")
      assert length(p["wheel_timing"]["slew_legs"]) >= 2

      assert_in_delta p["max_accel_deg_s2"],
                      Enum.max(
                        Enum.map(
                          p["wheel_timing"]["slew_legs"],
                          & &1["acceleration_limit_deg_s2"]
                        )
                      ),
                      1.0e-12

      for e <- p["wheel_timing"]["slew_legs"],
          do: assert(Enum.min(e["torque_margin_nm"]) >= -1.0e-10)

      KeepOutTruth.verify(p, [@cone])
    end
  end
end
