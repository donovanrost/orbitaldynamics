defmodule Orbital.Attitude.Motion.Agility do
  @moduledoc "Prepared wheel geometry and directional limits at zero total momentum."
  alias Orbital.Attitude.Motion.Allocation
  alias Orbital.Foundation.Vector3, as: V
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

    rows = motor_rows(s.allocator)
    # The same facet row may drive several wheels. Project it once and
    # use the tightest motor cap, retaining the index for each wheel.
    projections =
      for {rs, i} <- Enum.with_index(rows), r <- rs, reduce: %{} do
        acc ->
          u = elem(s.motor, i) * (1 - s.torque_headroom_fraction) - abs(V.dot(r, s.disturbance))
          Map.update(acc, r, {u, i}, &min(&1, {u, i}))
      end

    projections = Map.to_list(projections)
    ids = Enum.with_index(projections) |> Map.new(fn {{r, _}, i} -> {r, i} end)

    motors =
      for {r, {u, i}} <- projections do
        {r, V.norm(r), u, elem(Enum.at(caps, i), 4)}
      end

    by_wheel =
      for {rs, i} <- Enum.with_index(rows) do
        for r <- rs do
          u = elem(s.motor, i) * (1 - s.torque_headroom_fraction) - abs(V.dot(r, s.disturbance))
          {Map.fetch!(ids, r), u}
        end
      end

    %{
      hardware: s,
      motors: motors,
      by_wheel: by_wheel,
      null: bias,
      regions: regions,
      caps: caps,
      momentum_headroom_fraction: s.momentum_headroom_fraction,
      torque_headroom_fraction: s.torque_headroom_fraction
    }
  end

  defp motor_rows({:minimax, fan}) do
    fan |> leaves() |> Enum.zip_with(&Enum.uniq/1)
  end

  defp motor_rows({_, rows}), do: Enum.map(rows, &[&1])
  defp leaves({:rows, rows}), do: [rows]
  defp leaves(fan), do: Enum.flat_map(fan, fn {_, region} -> leaves(region) end)

  @doc """
  Evaluate ordered body axes against one prepared zero-total-momentum model.
  Directions are used verbatim. Declared caps are in degrees/s and degrees/s².
  Returns the same values and binding labels as `limits_for_axis/4`.
  """
  def limits_for_axes(model, axes, rate, accel) do
    case Orbital.Attitude.Native.agility_limits(model.regions, model.caps, axes, rate, accel) do
      :arithmetic_error ->
        raise ArithmeticError

      :scalar ->
        Enum.map(axes, &limits_for_axis(model, &1, rate, accel))

      results ->
        caps = List.to_tuple(model.caps)

        Enum.map(results, fn {v, a, i, j, _leaf} ->
          {if(i == 0, do: rate, else: v), if(j == 0, do: accel, else: a),
           if(i == 0, do: "declared_rate_cap", else: elem(elem(caps, i - 1), 3)),
           if(j == 0, do: "declared_accel_cap", else: elem(elem(caps, j - 1), 4))}
        end)
    end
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
