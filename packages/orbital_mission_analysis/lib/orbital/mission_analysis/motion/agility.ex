defmodule Orbital.MissionAnalysis.Motion.Agility do
  @moduledoc "Directional wheel limits for fixed-axis motion at zero total momentum and external torque."
  alias Orbital.MissionAnalysis.Motion.Allocation
  @deg 180 / :math.pi()

  def new(s) do
    h = s.initial
    n = tuple_size(h)

    bias =
      case s.allocator do
        {:pinv, rows} ->
          Allocation.momentum({:pinv, rows}, {0, 0, 0}, h, Allocation.body(s.axes, h))

        _ ->
          Tuple.duplicate(0.0, n)
      end

    caps =
      for i <- 0..(n - 1) do
        limit = elem(s.capacity, i) * (1 - s.momentum_headroom_fraction)
        b = elem(bias, i)

        unless abs(b) < limit,
          do:
            raise(
              ArgumentError,
              "initial null momentum must be inside usable wheel capacity for timing"
            )

        {@deg * (limit + b), @deg * (limit - b),
         @deg * elem(s.motor, i) * (1 - s.torque_headroom_fraction), "wheel_momentum:#{i + 1}",
         "motor_torque:#{i + 1}"}
      end

    regions =
      case s.allocator do
        {:minimax, fan} -> Allocation.transform(fan, s.inertia)
        {_, rows} -> Allocation.transform({:rows, rows}, s.inertia)
      end

    %{
      regions: regions,
      caps: caps,
      momentum_headroom_fraction: s.momentum_headroom_fraction,
      torque_headroom_fraction: s.torque_headroom_fraction
    }
  end

  def limits_for_axis(model, axis, rate, accel) do
    limits(
      Allocation.select(model.regions, axis),
      model.caps,
      axis,
      rate,
      accel,
      "declared_rate_cap",
      "declared_accel_cap"
    )
  end

  defp limits([], [], _, v, a, vh, au), do: {v, a, vh, au}

  defp limits(
         [{i, j, k} | rows],
         [{plus, minus, u, wh, wu} | caps],
         {x1, x2, x3} = axis,
         v,
         a,
         vh,
         au
       ) do
    x = i * x1 + j * x2 + k * x3
    h = if x < 0, do: minus, else: plus
    c = abs(x)
    {v, vh} = if v * c > h, do: {h / c, wh}, else: {v, vh}
    {a, au} = if a * c > u, do: {u / c, wu}, else: {a, au}
    limits(rows, caps, axis, v, a, vh, au)
  end
end
