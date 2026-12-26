defmodule Orbital.Estimation.Station.Geometry do
  @moduledoc false
  import Orbital.Estimation.Station.Differential
  alias Orbital.Estimation.Station.Atmosphere
  alias Orbital.Foundation.Vector3
  @c 299_792.458

  # Third-order central-gravity shift. Add the zonal acceleration to the
  # quadratic term to capture the velocity change during a LEO downlink.
  def motion(r, v, body) do
    r2 = dot(r, r)
    k = divide(-body.mu_km3_s2, mul(r2, sqrt(r2)))
    central = times(r, k)
    jerk = times(minus(v, times(r, divide(mul(3, dot(r, v)), r2))), k)
    {x, y, z} = r
    q = divide(mul(5, mul(z, z)), r2)

    jscale =
      divide(
        mul(k, 1.5 * (body.j2 || 0) * body.equatorial_radius_km * body.equatorial_radius_km),
        r2
      )

    zonal = times({mul(x, sub(1, q)), mul(y, sub(1, q)), mul(z, sub(3, q))}, jscale)
    {r, v, plus(central, zonal), jerk}
  end

  def shift({r, v, a, j}, t) do
    p = plus(r, times(plus(v, times(plus(times(a, 0.5), times(j, divide(t, 6))), t)), t))
    {p, plus(v, times(plus(a, times(j, mul(0.5, t))), t))}
  end

  def rotate(v, %{spin: w}, _) when w == 0, do: v

  def rotate(v, %{spin: w, axis: axis}, dt) do
    angle = mul(dt, w)
    # 2 sin²(angle/2) avoids cancellation at subsecond station rotations.
    s = sin(mul(0.5, angle))
    transverse = cross(axis, v)

    plus(
      v,
      plus(times(transverse, sin(angle)), times(cross(axis, transverse), mul(2, mul(s, s))))
    )
  end

  alias Orbital.Estimation.Station.{Frequency, Ionosphere}

  # All rays point from ground to spacecraft. The sign advances (+1) or
  # retards (-1) the unknown event from the known end of each leg.
  def evaluate(state, station, path, kind) do
    with {:ok, legs} <- trace(state, station, path, kind in [:range_rate, :frequency]) do
      observable(kind, legs, station)
    end
  end

  def trace(state, station, path, rates) do
    r = seed(state.position_km, 0)
    v = seed(state.velocity_km_s, 3)

    case station do
      %{tag: :transmit} when path == :downlink ->
        with {:ok, leg} <- ground(r, v, station, 0.0, 1, 1, rates), do: {:ok, [leg]}

      %{tag: :transmit} ->
        spacecraft(r, v, Map.get(station, :tx, station), station, 1, rates)

      _ ->
        other = if path != :downlink, do: Map.get(station, :tx, station)
        spacecraft(r, v, station, other, -1, rates)
    end
  end

  defp spacecraft(r, v, s, other, sign, rates) do
    m = motion(r, v, s.body)
    {p0, v0, a, j} = m
    plain = {values(p0), values(v0), values(a), values(j)}

    if values(r) == s.origin do
      {:invalid, :coincident_station}
    else
      with {:ok, offset} <-
             solve(
               0.0,
               fn t ->
                 {p, _} = shift(plain, t)
                 sign * Vector3.norm(Vector3.subtract(p, s.origin)) / @c
               end,
               10
             ) do
        {fixed, velocity} = shift(m, offset)
        ray0 = minus(fixed, s.origin)
        len0 = norm(ray0)
        u0 = Vector3.scale(values(ray0), 1 / value(len0))
        speed = values(velocity)
        # Differentiate the converged scalar root instead of the iterations.
        delta = divide(sub(len0, value(len0)), sign * @c - Vector3.dot(u0, speed))
        bounce = plus(fixed, times(speed, delta))
        ray = minus(bounce, s.origin)
        len = add(value(len0), mul(sign * @c, delta))
        u = times(ray, divide(1, len))

        if value(dot(u, s.up)) < s.min_sin do
          {:invalid, :below_mask}
        else
          leg = %{ray: ray, length: len, unit: u, up: s.up, site: s}

          {leg, velocity, factor} =
            if rates do
              {_, _, acc, jerk} = plain
              vel = plus(velocity, times(Vector3.add(acc, Vector3.scale(jerk, offset)), delta))

              rate =
                divide(dot(u, minus(vel, s.velocity)), sub(1, divide(dot(u, vel), sign * @c)))

              factor = add(1, divide(rate, sign * @c))

              {Map.merge(leg, %{
                 rate: rate,
                 relative_velocity: minus(times(vel, factor), s.velocity)
               }), vel, factor}
            else
              {leg, velocity, 1}
            end

          if other do
            with {:ok, next} <-
                   ground(bounce, velocity, other, add(offset, delta), factor, sign, rates) do
              {:ok, if(sign == 1, do: [next, leg], else: [leg, next])}
            end
          else
            {:ok, [leg]}
          end
        end
      end
    end
  end

  defp solve(_, _, 0), do: {:invalid, :light_time_not_converged}

  defp solve(t, f, n) do
    next = f.(t)

    if abs(value(next) - value(t)) <= 2.0e-16 * max(1.0, abs(value(t))),
      do: {:ok, next},
      else: solve(next, f, n - 1)
  end

  # Drift is the ITRF coordinate derivative expressed in receive axes.
  # Advance it inside the rotation, including the implicit transmit-time partial.
  defp transmit(%{drift: nil} = s, t), do: rotate(s.origin, s, t)
  defp transmit(s, t), do: rotate(plus(s.origin, times(s.drift, t)), s, t)
  defp speed(%{drift: nil} = s, p, _), do: cross(s.omega, p)
  defp speed(s, p, t), do: plus(cross(s.omega, p), rotate(s.drift, s, t))

  defp ground(p, v, s, tb, factor, sign, rates) do
    bounce = values(p)

    with {:ok, offset} <-
           solve(
             value(tb),
             fn t ->
               value(tb) + sign * Vector3.norm(Vector3.subtract(bounce, transmit(s, t))) / @c
             end,
             10
           ) do
      fixed = transmit(s, offset)

      if bounce == fixed do
        {:invalid, :coincident_station}
      else
        ray0 = minus(p, fixed)
        len0 = norm(ray0)
        u0 = Vector3.scale(values(ray0), 1 / value(len0))
        v0 = speed(s, fixed, offset)
        rhs = add(tb, divide(len0, sign * @c))
        delta = divide(sub(rhs, value(rhs)), 1 + Vector3.dot(u0, v0) / (sign * @c))
        origin = plus(fixed, times(v0, delta))
        te = add(offset, delta)
        ray = minus(p, origin)
        len = sub(len0, mul(Vector3.dot(u0, v0), delta))
        u = times(ray, divide(1, len))
        up = rotate(s.up, s, te)

        if value(dot(u, up)) < s.min_sin do
          {:invalid, :below_mask}
        else
          leg = %{length: len, unit: u, up: up, site: s}

          if rates do
            vs = speed(s, origin, te)

            rate =
              divide(mul(dot(u, minus(v, vs)), factor), add(1, divide(dot(u, vs), sign * @c)))

            tag_rate = add(factor, divide(rate, sign * @c))

            {:ok,
             Map.merge(leg, %{
               rate: rate,
               tag_rate: tag_rate,
               relative_velocity: minus(times(v, factor), times(vs, tag_rate))
             })}
          else
            {:ok, leg}
          end
        end
      end
    end
  end

  defp observable(kind, [down | _], s) when kind in [:azel, :radec] do
    {x, y, z} =
      if kind == :azel,
        do: {dot(s.north, down.ray), dot(s.east, down.ray), dot(s.up, down.ray)},
        else: down.ray

    h2 = add(mul(x, x), mul(y, y))

    if value(h2) <= 1.0e-28 * value(down.length) * value(down.length) do
      {:invalid, :singular_angles}
    else
      a = atan2(y, x)
      e = atan2(z, sqrt(h2))

      if kind == :azel and s.refraction and value(e) < 0 do
        {:invalid, :refraction_below_horizon}
      else
        elev = if kind == :azel and s.refraction, do: Atmosphere.apparent(e, s.height), else: e
        {:ok, [if(value(a) < 0, do: add(a, 2 * :math.pi()), else: a), elev]}
      end
    end
  end

  defp observable(kind, legs, s) do
    length = total(legs, :length)
    rate = if kind in [:frequency, :range_rate], do: total(legs, :rate), else: 0

    with {:ok, carrier} <- carrier(s, length, rate),
         {:ok, {path, speed}} <- media(legs, kind, s, carrier, length, rate) do
      case kind do
        :frequency ->
          offset = if s.tag == :receive, do: divide(path, -@c), else: 0

          with {:ok, f, _, _} <- sample(s, offset) do
            ratio =
              if s.tag == :receive,
                do: sub(1, divide(speed, @c)),
                else: divide(1, add(1, divide(speed, @c)))

            {:ok, [mul(s.ratio, mul(f, ratio))]}
          end

        :range_rate ->
          {:ok, [speed]}

        _ ->
          {:ok, [path]}
      end
    end
  end

  defp total([a], field), do: Map.fetch!(a, field)
  defp total([a, b], field), do: add(Map.fetch!(a, field), Map.fetch!(b, field))

  defp sample(s, offset) do
    with {:ok, f, r, i} <- Frequency.sample(s.profile, s.time, value(offset)) do
      {:ok, add(f, mul(r, sub(offset, value(offset)))), r, i}
    end
  end

  defp carrier(%{iono: iono} = s, length, rate) when iono != nil do
    if s.nominal do
      {:ok, s.nominal}
    else
      {offset, factor} =
        if s.tag == :receive, do: {divide(length, -@c), sub(1, divide(rate, @c))}, else: {0, 1}

      with {:ok, f, r, _} <- sample(s, offset) do
        df = mul(r, factor)
        {:ok, %{uplink: {f, df}, downlink: {mul(f, s.ratio), mul(df, s.ratio)}}}
      end
    end
  end

  defp carrier(_, _, _), do: {:ok, nil}

  defp media([%{site: %{atmosphere: nil}}], _, _, nil, l, r), do: {:ok, {l, r}}

  defp media([%{site: %{atmosphere: nil}}, %{site: %{atmosphere: nil}}], _, _, nil, l, r),
    do: {:ok, {l, r}}

  defp media([down | rest], kind, s, carrier, l, r) do
    with {:ok, pair} <- correct(down, :downlink, kind, s, carrier, {l, r}) do
      case rest do
        [] -> {:ok, pair}
        [up] -> correct(up, :uplink, kind, s, carrier, pair)
      end
    end
  end

  defp correct(leg, key, kind, s, carrier, {l, r}) do
    atm = leg.site.atmosphere
    ion = carrier && s.iono[key]
    sine = dot(leg.unit, leg.up)

    if atm && value(sine) <= 0 do
      {:invalid, :troposphere_below_horizon}
    else
      ds =
        if kind in [:range_rate, :frequency] do
          spin = times(cross(leg.site.omega, leg.up), Map.get(leg, :tag_rate, 1.0))

          add(
            divide(sub(dot(leg.relative_velocity, leg.up), mul(sine, leg.rate)), leg.length),
            dot(leg.unit, spin)
          )
        else
          0
        end

      {a, b} =
        cond do
          is_nil(atm) -> {0, 0}
          kind in [:range_rate, :frequency] -> Atmosphere.delay(atm, sine, ds)
          true -> {Atmosphere.slant(atm, sine), 0}
        end

      if ion do
        {f, df} = carrier[key]
        {i, di} = Ionosphere.delay(ion, sine, ds, f, df)
        {:ok, {add(add(l, a), if(kind == :range, do: i, else: mul(-1, i))), sub(add(r, b), di)}}
      else
        {:ok, {add(l, a), add(r, b)}}
      end
    end
  end

  defp values({x, y, z}), do: {value(x), value(y), value(z)}

  defp seed({x, y, z}, i), do: {variable(x, i), variable(y, i + 1), variable(z, i + 2)}
end
