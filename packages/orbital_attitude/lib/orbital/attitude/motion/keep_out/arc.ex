defmodule Orbital.Attitude.Motion.KeepOut.Arc do
  @moduledoc false
  alias Orbital.Foundation.{Arguments, Quaternion, Vector3}
  alias Quaternion, as: Q
  alias Vector3, as: V
  @rad :math.pi() / 180
  @guard_deg 1.0e-8
  @depth 4

  def point(q, t), do: %{q: q, k: {1, 0, 0}, angle: 0, origin: 0, t: t, stop: t, dt: 0, ta: 0}

  def phase(p, origin) do
    dt = p["ends_after_s"] - p["starts_after_s"]
    w = List.to_tuple(p["angular_velocity_inertial_deg_s"])
    a = List.to_tuple(p["angular_acceleration_inertial_deg_s2"])
    r = V.scale(V.add(w, V.scale(a, dt / 2)), dt)
    arc = arc(Q.new!(p["quaternion_wxyz"]), r, p["starts_after_s"], dt, p["kind"])
    %{arc | origin: origin, stop: p["ends_after_s"]}
  end

  def arc(q, r, t, dt, ta) do
    angle = V.norm(r)
    k = if angle == 0, do: {1, 0, 0}, else: V.scale(r, 1 / angle)
    %{q: q, k: k, angle: angle, origin: 0, t: t, stop: t + dt, dt: dt, ta: ta}
  end

  def at(a, theta), do: Q.multiply(Q.increment(V.scale(a.k, theta)), a.q)

  defp travel(_, 0), do: 0.0
  defp travel(_a, t) when t <= 0, do: 0.0
  defp travel(a, t) when t >= a.dt, do: a.angle
  defp travel(%{ta: "brake"} = a, t), do: a.angle * (1 - (1 - t / a.dt) * (1 - t / a.dt))
  defp travel(%{ta: "ramp_to_tracking"} = a, t), do: a.angle * t * t / (a.dt * a.dt)

  defp travel(a, t) do
    v = a.angle / (a.dt - a.ta)

    cond do
      t < a.ta -> v * t * t / (2 * a.ta)
      t > a.dt - a.ta -> a.angle - v * (a.dt - t) * (a.dt - t) / (2 * a.ta)
      true -> v * (t - a.ta / 2)
    end
  end

  def check(arcs, cones, candidate \\ false) do
    if Enum.all?(cones, &is_tuple(&1.reference)) do
      paths = Enum.map(arcs, &path/1)

      case Orbital.Attitude.Native.slew_check(paths, rules(cones), candidate) do
        {:ok, ms} ->
          {:ok, margins(cones, ms)}

        {:blocked, i, high, travel, m} ->
          c = Enum.at(cones, i)

          {ref, radius} =
            if high, do: {V.scale(c.reference, -1), 180 - c.high}, else: {c.reference, c.low}

          {:blocked, {c, ref, radius, travel, m}}

        :inconclusive ->
          :inconclusive
      end
    else
      providers(arcs, cones, candidate)
    end
  end

  def path(a), do: {a.q, a.k, a.angle}
  def rules(cones), do: Enum.map(cones, &{&1.axis, &1.reference, &1.low, &1.high})
  def margins(cones, ms), do: Map.new(Enum.zip_with(cones, ms, &{&1.id, &2}))

  defp providers(arcs, cones, candidate) do
    Enum.reduce_while(arcs, {:ok, %{}}, fn arc, acc ->
      result =
        Enum.reduce_while(cones, acc, fn c, state ->
          case interval(arc, c, 0.0, arc.dt, @depth, candidate) do
            {:ok, m} -> {:cont, merge(state, c.id, m)}
            {:blocked, _} = r -> {:halt, r}
            reason when candidate -> {:halt, reason}
            reason -> {:cont, reason}
          end
        end)

      if match?({:blocked, _}, result) or (candidate and not match?({:ok, _}, result)),
        do: {:halt, result},
        else: {:cont, result}
    end)
  end

  defp merge({:ok, ms}, id, m), do: {:ok, Map.update(ms, id, m, &min(&1, m))}
  defp merge(other, _, _), do: other

  defp bound(r, _, _) when is_tuple(r), do: {:ok, r, 0, 0, 0}

  defp bound(r, x, y) do
    case r.({x, y}) do
      {:ok, u, l, h, d}
      when is_number(l) and is_number(h) and is_number(d) and l >= 0 and l <= h and h <= 180 and
             d >= 0 ->
        {:ok, Arguments.unit!(u, "cone centre"), l, h, d}

      :unknown ->
        :unknown

      _ ->
        raise ArgumentError, "invalid cone bound"
    end
  end

  # Add the epoch origin once, after accumulating the local clock just as
  # the emitted phases do. Epoch-scale rounding must not move a query
  # outside a provider's final record.
  defp epoch(a, t) when t == a.dt, do: a.origin + a.stop
  defp epoch(a, t), do: a.origin + (a.t + t)

  defp interval(a, c, x, y, depth, candidate) do
    with {:ok, u, l, h, d} <- bound(c.reference, epoch(a, x), epoch(a, y)) do
      left = travel(a, x)
      right = travel(a, y)
      {lo, p, hi, r} = extrema(a, c.axis, u, left, right)
      lower = if c.low <= -h, do: 360.0, else: lo - h - c.low
      upper = if c.high >= 180 - l, do: 360.0, else: c.high + l - hi
      m = min(lower, upper) - d

      cond do
        m >= @guard_deg ->
          {:ok, m}

        lo + d - l < c.low - 1.0e-10 ->
          {:blocked, {c, u, c.low + h, p, lo - h - c.low}}

        hi - d - h > c.high + 1.0e-10 ->
          {:blocked, {c, V.scale(u, -1), 180 - c.high - l, r, c.high + l - hi}}

        d == 0 and h == l and not candidate and m >= 0 ->
          {:ok, m}

        depth == 0 or x == y or (d == 0 and l == h) ->
          :inconclusive

        true ->
          mid = (x + y) / 2
          witness = if candidate, do: :skip, else: interval(a, c, mid, mid, 0, false)

          case witness do
            {:blocked, _} ->
              witness

            _ ->
              case interval(a, c, x, mid, depth - 1, candidate) do
                {:blocked, _} = bad -> bad
                reason when candidate and is_atom(reason) -> reason
                first -> combine(first, interval(a, c, mid, y, depth - 1, candidate))
              end
          end
      end
    end
  end

  defp combine({:ok, a}, {:ok, b}), do: {:ok, min(a, b)}
  defp combine(_, {:blocked, _} = b), do: b
  defp combine(:unknown, _), do: :unknown
  defp combine(_, :unknown), do: :unknown
  defp combine(_, _), do: :inconclusive

  # Rodrigues' formula gives A + B cos(theta) + C sin(theta) for the
  # dot product. Evaluate angles with atan2 even close to a cone pole.
  defp extrema(a, axis, u, left, right) do
    v = Q.rotate(a.q, axis)
    parallel = V.scale(a.k, V.dot(a.k, v))
    b = V.subtract(v, parallel)
    c = V.cross(a.k, v)

    angle = fn t ->
      z =
        if t == 0,
          do: v,
          else:
            V.add(
              parallel,
              V.add(V.scale(b, :math.cos(t * @rad)), V.scale(c, :math.sin(t * @rad)))
            )

      :math.atan2(V.norm(V.cross(z, u)), V.dot(z, u)) / @rad
    end

    first = angle.(left)

    if left == right do
      {first, left, first, left}
    else
      last = angle.(right)
      peak = :math.atan2(V.dot(c, u), V.dot(b, u)) / @rad
      peak = peak + 360 * :math.ceil((left - peak) / 360)
      trough = if peak - 180 >= left, do: peak - 180, else: peak + 180

      {lo, p} =
        if peak <= right, do: {angle.(peak), peak}, else: min({first, left}, {last, right})

      {hi, r} =
        if trough <= right, do: {angle.(trough), trough}, else: max({first, left}, {last, right})

      {lo, p, hi, r}
    end
  end
end
