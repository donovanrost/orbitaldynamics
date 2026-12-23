defmodule Orbital.Attitude.Motion.Momentum do
  @moduledoc "Inertial angular momentum along a prescribed body-to-inertial attitude history."
  alias Orbital.Attitude.Motion
  alias Motion.{Allocation, Inertia}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180
  @zero {0, 0, 0}

  def initial(s, q, w) do
    Q.rotate(
      q,
      V.add(Inertia.mul(s.inertia, V.scale(body(q, w), @rad)), Allocation.body(s.axes, s.initial))
    )
  end

  def source(m, p) do
    p[:momentum] || m[:initial_total] ||
      initial(
        m.hardware,
        Q.new!(p["quaternion_wxyz"]),
        List.to_tuple(p["angular_velocity_inertial_deg_s"])
      )
  end

  defp body(q, v), do: Q.rotate(Q.inverse(q), v)

  def wheels(m, %{"angular_velocity_inertial_deg_s" => [x, y, z]}, l)
      when x == 0 and y == 0 and z == 0 and l == @zero, do: Tuple.to_list(m.null)

  def wheels(m, p, l) do
    q = Q.new!(p["quaternion_wxyz"])
    w = body(q, List.to_tuple(p["angular_velocity_inertial_deg_s"]))
    v = V.subtract(body(q, l), Inertia.mul(m.hardware.inertia, V.scale(w, @rad)))
    Allocation.momentum(m.hardware.allocator, v, m.null, @zero) |> Tuple.to_list()
  end

  def path_dependent?(%{hardware: s}) do
    s.disturbance != @zero or Enum.any?(s.unload_modes, fn {_, t} -> t != @zero end)
  end

  # Integrate the actual assembled clock, including mode switches and clipped commands.
  @nodes [
    {0.1834346424956498, 0.362683783378362},
    {0.525532409916329, 0.3137066458778873},
    {0.7966664774136267, 0.2223810344533745},
    {0.9602898564975363, 0.1012285362903763}
  ]
  def advance(l, _, t) when t == @zero, do: l

  def advance(l, plan, t) do
    Enum.reduce(plan["phases"], l, fn p, acc ->
      dt = p["ends_after_s"] - p["starts_after_s"]

      {phase, offset} =
        Motion.phase_clock(
          p,
          plan["source_epoch_s"],
          plan["source_epoch_s"] + p["starts_after_s"]
        )

      k = Motion.phase_at(phase, offset)

      if k.angular_velocity_deg_s == @zero and k.angular_acceleration_deg_s2 == @zero do
        V.add(acc, V.scale(Q.rotate(k.quaternion, t), dt))
      else
        half = dt / 2

        for {x, w} <- @nodes, sign <- [-1, 1], reduce: acc do
          sum ->
            q = Motion.phase_at(phase, offset + half * (1 + sign * x)).quaternion
            V.add(sum, V.scale(Q.rotate(q, t), half * w))
        end
      end
    end)
  end

  def track(l, _, t) when t == @zero, do: l

  def track(l, [p | rest], t) do
    {total, _, _} =
      Enum.reduce(rest, {l, p["epoch_s"], rotate(p, t)}, fn point, {sum, time, f} ->
        next = rotate(point, t)
        dt = point["epoch_s"] - time
        {V.add(sum, V.scale(V.add(f, next), dt / 2)), point["epoch_s"], next}
      end)

    total
  end

  defp rotate(p, t), do: Q.rotate(Q.new!(p["quaternion_wxyz"]), t)

  def report({:ok, plan}, source, dest, %{agility: m}) do
    l = m[:l] || source(m, source)
    last = advance(l, plan, m.hardware.disturbance)
    timing = plan["wheel_timing"] || Motion.Envelope.fixed(m, plan, l)
    nominal = Map.get(timing, "zero_momentum_required_s", plan["required_s"])

    data = %{
      "initial_total_inertial_nms" => Tuple.to_list(l),
      "final_total_inertial_nms" => Tuple.to_list(last),
      "initial_wheel_momentum_nms" => m[:h0] || wheels(m, source, l),
      "final_wheel_momentum_nms" => m[:h1] || wheels(m, dest, last),
      "zero_momentum_required_s" => nominal,
      "duration_change_s" => plan["required_s"] - nominal
    }

    {:ok, Map.put(plan, "wheel_timing", Map.merge(timing, data))}
  end

  def report(result, _, _, _), do: result
end
