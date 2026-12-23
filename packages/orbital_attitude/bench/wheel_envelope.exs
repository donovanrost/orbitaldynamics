# MIX_ENV=prod mix run bench/wheel_envelope.exs
defmodule WheelSweep do
  alias Orbital.Attitude.Motion
  alias Motion.{Agility, Allocation, Inertia}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180
  @zero {0, 0, 0}
  @inertia {{3, 1, 0}, {1, 3, 0}, {0, 0, 3}}
  @steps 256

  def run do
    for raw <- [
          [{1, 0, 0.7}, {0, 1, 0.7}, {-1, 0, 0.7}, {0, -1, 0.7}],
          [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}, {1, 1, 1}, {2, -1, 3}, {1, 4, -2}]
        ],
        law <- ["pseudoinverse", "minimax"] do
      axes = Enum.map(raw, &unit/1)
      caps = Tuple.duplicate(0.2, length(axes))
      allocator = Allocation.prepare(axes, caps, law)

      s = %{
        axes: axes,
        allocator: allocator,
        capacity: caps,
        motor: Tuple.duplicate(0.1, length(axes)),
        initial: Tuple.duplicate(0, length(axes)),
        disturbance: @zero,
        inertia: @inertia,
        momentum_headroom_fraction: 0,
        torque_headroom_fraction: 0
      }

      limits = %{
        max_rate_deg_s: 100,
        max_accel_deg_s2: 100,
        settling_s: 0,
        agility: Agility.new(s)
      }

      cases =
        for x <- [-1, 1],
            y <- [-1, 0, 1],
            z <- [-1, 0, 1],
            l <- [{0.03, 0.02, 0.01}, {-0.01, 0.04, -0.02}, {0, 0, 0.1}],
            do: {unit({x, y, z}), l}

      IO.inspect({length(axes), law})

      stats(cases, fn {axis, l} ->
        p = %{
          "epoch_s" => 0,
          "quaternion_wxyz" => [1, 0, 0, 0],
          "angular_velocity_inertial_deg_s" => [0, 0, 0]
        }

        q = %{
          p
          | "epoch_s" => 100,
            "quaternion_wxyz" => Tuple.to_list(Q.increment(V.scale(axis, 90)))
        }

        {:ok, plan} = Motion.transition(Map.put(p, :momentum, l), q, limits)

        rows =
          for phase <- plan["phases"],
              duration = phase["ends_after_s"] - phase["starts_after_s"],
              duration > 0,
              phase["kind"] != "hold",
              i <- 0..@steps do
            k = Motion.phase_at(phase, duration * i / @steps)
            inv = Q.inverse(k.quaternion)
            h = Q.rotate(inv, l)
            w = Q.rotate(inv, V.scale(k.angular_velocity_deg_s, @rad))
            a = Q.rotate(inv, V.scale(k.angular_acceleration_deg_s2, @rad))
            {h, Inertia.mul(@inertia, w), Inertia.mul(@inertia, a), V.cross(w, h), side(i)}
          end

        true = feasible?(rows, s, 1.0)

        {ratio, _} =
          Enum.reduce(1..22, {1.0, 8.0}, fn _, {lo, hi} ->
            mid = (lo + hi) / 2
            if feasible?(rows, s, mid), do: {mid, hi}, else: {lo, mid}
          end)

        ratio
      end)

      if law == "minimax", do: stats(cases, &torque_ratio(&1, s))
    end
  end

  defp feasible?(rows, s, rate) do
    Enum.all?(rows, fn {h, jw, ja, gyro, side} ->
      m = V.subtract(h, V.scale(jw, rate))
      u = V.add(V.scale(ja, -rate * rate), V.scale(gyro, -rate))

      peak(Allocation.momentum(s.allocator, m, s.initial, @zero)) <= 0.2 + 1.0e-12 and
        peak(Allocation.torque(s.allocator, m, u, side)) <= 0.1 + 1.0e-12
    end)
  end

  # Same 90-degree command on every array, including both sides of switches.
  defp torque_ratio({e, l}, s) do
    j = Inertia.mul(@inertia, e)
    a = 0.02
    v = 0.04
    theta = :math.pi() / 2

    samples =
      for {start, dt, w, b} <- [
            {0, 2, 0, a},
            {v, (theta - 2 * v) / v, v, 0},
            {theta - v, 2, v, -a}
          ],
          i <- 0..@steps do
        t = i * dt / @steps
        h = Q.rotate(Q.increment(V.scale(e, -(start + w * t + b * t * t / 2) / @rad)), l)
        speed = w + b * t
        cross = V.cross(e, h)
        m = V.subtract(h, V.scale(j, speed))
        u = V.add(V.scale(j, -b), V.scale(cross, -speed))
        peak(Allocation.torque(s.allocator, m, u, side(i)))
      end

    bound =
      Enum.max(
        for {r, _, _, _} <- Agility.new(s).motors do
          x = V.dot(r, V.cross(e, l))
          y = V.dot(r, V.subtract(l, V.scale(e, V.dot(e, l))))
          g = if x * y >= 0, do: :math.sqrt(x * x + y * y), else: max(abs(x), abs(y))
          abs(V.dot(r, j)) * a + v * g
        end
      )

    bound / Enum.max(samples)
  end

  defp stats(cases, f) do
    results = Enum.sort(for c <- cases, do: {f.(c), c})

    IO.inspect(%{
      minimum: elem(hd(results), 0),
      count: length(results),
      median: (elem(Enum.at(results, 26), 0) + elem(Enum.at(results, 27), 0)) / 2,
      maximum: List.last(results)
    })
  end

  defp peak(values), do: Enum.max(for x <- Tuple.to_list(values), do: abs(x))
  defp side(@steps), do: -1
  defp side(_), do: 1
  defp unit(v), do: V.scale(v, 1 / V.norm(v))
end

WheelSweep.run()
