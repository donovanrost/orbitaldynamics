defmodule Orbital.Attitude.Motion.WheelArrayTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Quaternion, Vector3}
  alias Vector3, as: V
  alias Orbital.Attitude.Motion
  alias Motion.{Agility, Allocation, Inertia, RigidBody}
  alias Orbital.MissionAnalysis.Resource.ReactionWheels, as: Wheels
  @xyz [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
  @full [[3, 1, 0], [1, 3, 0], [0, 0, 3]]
  @deg 180 / :math.pi()
  @zero {0, 0, 0}

  defp unit(v), do: V.scale(v, 1 / V.norm(v))
  defp axis(v), do: Tuple.to_list(unit(v))
  defp pyramid(z), do: Enum.map([{1, 0, z}, {0, 1, z}, {-1, 0, z}, {0, -1, z}], &axis/1)

  defp arrays do
    [
      @xyz,
      @xyz ++ [axis({1, 1, 1})],
      pyramid(:math.sqrt(2)),
      pyramid(0.7),
      tl(pyramid(0.7)),
      @xyz ++ [axis({1, 1, 1}), axis({2, -1, 3}), axis({1, 4, -2})],
      @xyz ++ [[0.6, 0.8, 0]],
      @xyz ++ [[-1, 0, 0]]
    ]
  end

  defp hardware(axes, law, opts \\ %{}) do
    n = length(axes)

    config = %{
      "wheel_axes_body" => axes,
      "allocation" => law,
      "inertia_tensor_kg_m2" => @full,
      "initial_momentum_nms" => List.duplicate(0, n),
      "momentum_capacity_nms" => List.duplicate(0.2, n),
      "max_motor_torque_nm" => List.duplicate(0.1, n),
      "disturbance_torque_body_nm" => [0, 0, 0],
      "max_unload_torque_body_nm" => [0, 0, 0.05],
      "unload_modes" => %{"dump" => %{"external_torque_body_nm" => [0, 0, -0.05]}}
    }

    {:ok, s, _} = Wheels.prepare(nil, nil, Map.merge(config, opts))
    s
  end

  defp caps(s, e), do: Agility.limits_for_axis(Agility.new(s), e, 1000, 1000)
  defp allocation(s, v), do: Allocation.momentum(s.allocator, v, s.initial, @zero)
  defp peak(h), do: Enum.max(Enum.map(h, &abs/1))

  test "principal triangle inequalities also apply after rotation" do
    assert Inertia.new!([[2, 1, 0], [1, 2, 0], [0, 0, 4]])

    for bad <- [
          [[2, 1, 0], [1, 2, 0], [0, 0, 4.01]],
          [[2, 2, 0], [2, 2, 0], [0, 0, 3]],
          [[2, 0, 1], [0, 2, 0], [0, 0, 2]]
        ] do
      assert_raise ArgumentError, fn -> Inertia.new!(bad) end
    end

    for z <- [0, 1.0e-7] do
      assert_raise ArgumentError, ~r/rank three/, fn ->
        hardware([[1, 0, 0], [0, 1, 0], axis({1, 1, z})], "pseudoinverse")
      end
    end

    # Rotating principal moments (4,2,3) through 45 degrees gives @full.
    c = RigidBody.new!(%{inertia_tensor_kg_m2: @full, max_body_torque_nm: [10, 10, 10]})
    p = pose({1, 0, 0, 0}, {@deg, 0, 0}, {0, @deg, 0})
    [x, y, z] = RigidBody.at(p, c)["required_body_torque_nm"]
    assert_in_delta x, 1, 1.0e-12
    assert_in_delta y, 3, 1.0e-12
    assert_in_delta z, 1, 1.0e-12
  end

  test "signed facet supports certify optimal peak, including redundant faces and surviving triads" do
    for axes <- arrays(), j <- [@full, Inertia.diagonal([4, 2, 3])] do
      [pin, mini] =
        for law <- ~w(pseudoinverse minimax),
            do: hardware(axes, law, %{"inertia_tensor_kg_m2" => j})

      normals =
        for a <- mini.axes, b <- mini.axes, n = V.cross(a, b), V.norm(n) > 1.0e-10, do: unit(n)

      for e <- normals ++ [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}, {0.36, 0.48, 0.8}] do
        v = Inertia.mul(mini.inertia, e)
        h = allocation(mini, v)
        assert h == allocation(mini, v)
        assert V.norm(V.subtract(Allocation.body(mini.axes, h), v)) < 1.0e-11

        gauge =
          Enum.max(
            for n <- normals,
                do: abs(V.dot(v, n)) / Enum.sum(for a <- mini.axes, do: abs(V.dot(a, n)))
          )

        assert_in_delta peak(Tuple.to_list(h)), gauge, 1.0e-11
        {rate, accel, _, _} = caps(mini, e)
        {pr, pa, _, _} = caps(pin, e)
        assert_in_delta rate, @deg * 0.2 / gauge, 1.0e-10
        assert rate + 1.0e-11 >= pr and accel + 1.0e-11 >= pa
        if length(axes) == 3, do: assert(caps(mini, e) == caps(pin, e))
      end
    end
  end

  test "directional batches preserve scalar bits, selected leaf and independent wheel bounds" do
    for axes <- arrays(),
        j <- [@full, Inertia.diagonal([4, 2, 3])],
        law <- ~w(pseudoinverse minimax) do
      n = length(axes)
      bias = if law == "minimax", do: 0, else: 0.01

      s =
        hardware(axes, law, %{
          "inertia_tensor_kg_m2" => j,
          "initial_momentum_nms" => [bias | List.duplicate(0, n - 1)],
          "momentum_headroom_fraction" => 0.1,
          "torque_headroom_fraction" => 0.2
        })

      m = Agility.new(s)
      normals = for a <- s.axes, b <- s.axes, u = V.cross(a, b), V.norm(u) > 1.0e-10, do: unit(u)

      directions =
        for {x, y, z} <- normals ++ s.axes ++ [{1, 1, 1}, {0, 0, 0}],
            sign <- [-1, 1],
            d <- [-2.220446049250313e-16, 0.0, 2.220446049250313e-16],
            do: V.scale({x + d, y, z}, sign)

      expected = Enum.map(directions, &Agility.limits_for_axis(m, &1, 1000, 1000))
      batch = Agility.limits_for_axes(m, directions, 1000, 1000)
      assert :erlang.term_to_binary(batch) == :erlang.term_to_binary(expected)
      raw = Orbital.Attitude.Native.agility_limits(m.regions, m.caps, directions, 1000, 1000)
      leaves = List.to_tuple(leaves(m.regions))

      for {e, {rate, acc, _, _}, {_, _, _, _, leaf}} <- Enum.zip([directions, batch, raw]) do
        rows = Allocation.select(m.regions, e)
        assert elem(leaves, leaf) === rows

        projected =
          for {row, i} <- Enum.with_index(rows), x = V.dot(row, e), x != 0 do
            bias = elem(m.null, i)
            limit = 0.2 * 0.9 + if(x < 0, do: -bias, else: bias)
            {@deg * limit / abs(x), @deg * 0.1 * 0.8 / abs(x)}
          end

        assert_in_delta rate, Enum.min([1000 | Enum.map(projected, &elem(&1, 0))]), 1.0e-10
        assert_in_delta acc, Enum.min([1000 | Enum.map(projected, &elem(&1, 1))]), 1.0e-10
      end
    end
  end

  defp leaves({:rows, rows}), do: [rows]
  defp leaves(fan), do: Enum.flat_map(fan, fn {_, child} -> leaves(child) end)

  test "continuous minimax splits and one-sided torque at a facet, subfacet and origin" do
    for extra <- [[0.6, 0.8, 0], [-1, 0, 0]],
        v <- [@zero, {1.6, 1.8, 1}, {0.6, 0.8, 1}, {1, 1, 1}, {0, 0, 1}],
        side <- [-1, 1] do
      s = hardware(@xyz ++ [extra], "minimax")
      d = {0.3, -0.7, 0.2}
      dt = side * 1.0e-7
      h = allocation(s, v)
      next = allocation(s, V.add(v, V.scale(d, dt)))
      u = Allocation.torque(s.allocator, v, d, side)

      for i <- 0..3 do
        assert abs(elem(next, i) - elem(h, i)) < 2.0e-7
        assert_in_delta (elem(next, i) - elem(h, i)) / dt, elem(u, i), 1.0e-8
      end
    end
  end

  test "parallel wheels show asymmetric invariant bias and a heterogeneous motor counterexample" do
    axes = @xyz ++ [[1, 0, 0]]

    opts = %{
      "initial_momentum_nms" => [0.05, 0, 0, -0.05],
      "momentum_capacity_nms" => [0.1, 1, 1, 1],
      "max_motor_torque_nm" => [1, 1, 1, 0.01]
    }

    s = hardware(axes, "pseudoinverse", opts)
    assert {v, a, "wheel_momentum:1", "motor_torque:4"} = caps(s, {1, 0, 0})
    assert_in_delta v, @deg * 0.15 * 2 / 3, 1.0e-12
    assert_in_delta elem(caps(s, {-1, 0, 0}), 0), v / 3, 1.0e-12
    assert_raise ArgumentError, ~r/inconsistent/, fn -> hardware(axes, "minimax", opts) end
    opts = Map.delete(opts, "initial_momentum_nms")
    mini = hardware(axes, "minimax", opts)
    assert_in_delta elem(caps(mini, {1, 0, 0}), 1), a * 0.55, 1.0e-12
    limit = hardware(axes, "pseudoinverse", Map.put(opts, "initial_momentum_nms", [0, 0, 0, 0.4]))
    assert_raise ArgumentError, ~r/null momentum/, fn -> Agility.new(limit) end
  end

  defp pose(q, w, a),
    do: %{
      "epoch_s" => 0,
      "quaternion_wxyz" => Tuple.to_list(q),
      "angular_velocity_inertial_deg_s" => Tuple.to_list(w),
      "angular_acceleration_inertial_deg_s2" => Tuple.to_list(a)
    }

  defp point(p, t) do
    k = Motion.phase_at(p, t)
    pose(k.quaternion, k.angular_velocity_deg_s, k.angular_acceleration_deg_s2)
  end

  defp interval(p, dt),
    do: %{
      kinematics_start: point(p, 0),
      kinematics_mid: point(p, dt / 2),
      kinematics_end: point(p, dt),
      mode: %{"name" => "idle"},
      activity_type: nil,
      phase: "transition"
    }

  defp plan(s) do
    src = pose({1, 0, 0, 0}, @zero, @zero)
    target = Quaternion.increment(V.scale({0.36, 0.48, 0.8}, 90))
    dst = %{pose(target, @zero, @zero) | "epoch_s" => 100}

    {:ok, plan} =
      Motion.transition(src, dst, %{
        max_rate_deg_s: 100,
        max_accel_deg_s2: 100,
        settling_s: 0,
        agility: Agility.new(s)
      })

    {Enum.filter(plan["phases"], &String.starts_with?(&1["kind"], "slew_")), target}
  end

  test "a biased null component survives a slew, disturbance and external unloading" do
    s =
      hardware(@xyz ++ [[1, 0, 0]], "pseudoinverse", %{
        "initial_momentum_nms" => [0.03, 0, 0, -0.03],
        "disturbance_torque_body_nm" => [0, 0, 0.001]
      })

    {phases, _} = plan(s)

    inputs =
      for p <- phases, dt = p["ends_after_s"] - p["starts_after_s"], do: {interval(p, dt), dt}

    rest = pose({1, 0, 0, 0}, @zero, @zero)

    dump = %{
      kinematics_start: rest,
      kinematics_mid: rest,
      kinematics_end: rest,
      activity_type: "momentum_unload",
      phase: "activity",
      mode: %{"name" => "dump", "parameters" => %{"momentum_unloading" => true}}
    }

    Enum.reduce(inputs ++ [{dump, 1}], Wheels.initial(s), fn {input, dt}, state ->
      {:ok, next, _} = Wheels.step(state, input, dt, s)
      {x, _, _, u} = Wheels.vector(next)
      assert_in_delta x - u, 0.06, 1.0e-12
      next
    end)
  end

  test "integrating the commanded torques reproduces the full-tensor slew at both limits" do
    for law <- ~w(pseudoinverse minimax) do
      s = hardware(pyramid(0.7), law)
      {phases, target} = plan(s)
      start = [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

      {_, final, hmax, umax} =
        Enum.reduce(phases, {Wheels.initial(s), start, 0, 0}, fn p, {state, y, hmax, umax} ->
          dt = p["ends_after_s"] - p["starts_after_s"]
          input = interval(p, dt)
          {:ok, next, r} = Wheels.step(state, input, dt, s)
          assert Enum.all?(r.checks, &(&1.status == :supported))
          u = r.metrics["motor_torque_mid_nm"]

          if p["kind"] == "slew_accelerate" do
            tighter = %{
              s
              | capacity: Tuple.duplicate(0.2 / (1 + 1.0e-9), 4),
                motor: Tuple.duplicate(0.1 / (1 + 1.0e-9), 4)
            }

            {:ok, _, over} = Wheels.step(state, input, dt, tighter)

            for suffix <- ["momentum", "motor_torque"],
                do:
                  assert(
                    Enum.any?(
                      over.checks,
                      &(&1.status == :violated and String.ends_with?(&1.id, suffix))
                    )
                  )
          end

          y =
            Enum.reduce(1..128, y, fn _, y ->
              next = rk4(y, dt / 128, fn z -> derivative(z, u, s.axes) end)
              assert peak(Enum.drop(next, 7)) <= 0.2 + 1.0e-11
              next
            end)

          {next, y, max(hmax, peak(Enum.drop(y, 7))), max(umax, peak(u))}
        end)

      assert_in_delta hmax, 0.2, 1.0e-10
      assert_in_delta umax, 0.1, 1.0e-10
      assert Quaternion.distance_deg(Quaternion.new!(Enum.take(final, 4)), target) / @deg < 1.0e-8
      assert peak(Enum.slice(final, 4, 3)) < 1.0e-8
    end
  end

  # Independent integration in body coordinates using the analytic inverse
  # of the rotated inertia. Do not normalize the quaternion at RK stages.
  defp derivative([q, i, j, k, x, y, z | h], u, axes) do
    total = V.add({3 * x + y, x + 3 * y, 3 * z}, sum_axes(axes, h))
    assert V.norm(total) < 1.0e-10
    {a, b, c} = V.add(sum_axes(axes, u), V.cross({x, y, z}, total))

    [
      -(i * x + j * y + k * z) / 2,
      (q * x + j * z - k * y) / 2,
      (q * y + k * x - i * z) / 2,
      (q * z + i * y - j * x) / 2,
      (b - 3 * a) / 8,
      (a - 3 * b) / 8,
      -c / 3 | u
    ]
  end

  defp sum_axes(axes, h),
    do: Enum.reduce(Enum.zip(axes, h), @zero, fn {a, x}, sum -> V.add(sum, V.scale(a, x)) end)

  defp plus(y, k, t), do: Enum.zip_with(y, k, &(&1 + t * &2))

  defp rk4(y, t, f) do
    a = f.(y)
    b = f.(plus(y, a, t / 2))
    c = f.(plus(y, b, t / 2))
    d = f.(plus(y, c, t))
    plus(y, Enum.zip_with([a, b, c, d], fn [a, b, c, d] -> a + 2 * b + 2 * c + d end), t / 6)
  end
end
