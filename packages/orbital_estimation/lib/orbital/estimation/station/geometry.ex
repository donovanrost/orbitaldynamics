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

  def evaluate(state, station, path, kind) do
    r = seed(state.position_km, 0)
    v = seed(state.velocity_km_s, 3)
    m = motion(r, v, station.body)

    if Vector3.norm(Vector3.subtract(state.position_km, station.origin)) == 0 do
      {:invalid, :coincident_station}
    else
      with {:ok, dt} <-
             solve(
               0.0,
               fn t ->
                 {p, _} = shift(m, t)
                 mul(norm(minus(p, station.origin)), -1 / @c)
               end,
               10
             ),
           {bounce, velocity} = shift(m, dt),
           ray = minus(bounce, station.origin),
           length = norm(ray),
           u = times(ray, divide(1, length)),
           true <- value(dot(u, station.up)) >= station.min_sin do
        d_rate =
          divide(dot(u, minus(velocity, station.velocity)), add(1, divide(dot(u, velocity), @c)))

        down = %{
          ray: ray,
          length: length,
          rate: d_rate,
          unit: u,
          dt: 0.0,
          up: station.up,
          relative_velocity: minus(times(velocity, sub(1, divide(d_rate, @c))), station.velocity)
        }

        with {:ok, legs} <- legs(path, down, bounce, velocity, station, dt) do
          observable(kind, legs, station)
        end
      else
        false -> {:invalid, :below_mask}
        err -> err
      end
    end
  end

  defp solve(_, _, 0), do: {:invalid, :light_time_not_converged}

  defp solve(t, f, n) do
    next = f.(t)

    if abs(value(next) - value(t)) <= 2.0e-16 * max(1.0, abs(value(t))),
      do: {:ok, f.(next)},
      else: solve(next, f, n - 1)
  end

  defp legs(:downlink, down, _, _, _, _), do: {:ok, [down]}

  defp legs(:two_way, down, p, v, s, tb) do
    with {:ok, te} <-
           solve(
             tb,
             fn t ->
               sub(tb, divide(norm(minus(p, rotate(s.origin, s, t))), @c))
             end,
             10
           ) do
      origin = rotate(s.origin, s, te)
      ray = minus(p, origin)
      len = norm(ray)
      u = times(ray, divide(1, len))
      vs = cross(s.omega, origin)
      bounce_rate = sub(1, divide(down.rate, @c))
      rate = divide(mul(dot(u, minus(v, vs)), bounce_rate), sub(1, divide(dot(u, vs), @c)))
      up = rotate(s.up, s, te)

      if value(dot(u, up)) < s.min_sin do
        {:invalid, :below_mask}
      else
        emit_rate = sub(bounce_rate, divide(rate, @c))

        leg = %{
          ray: ray,
          length: len,
          unit: u,
          rate: rate,
          dt: te,
          up: up,
          tag_rate: emit_rate,
          relative_velocity: minus(times(v, bounce_rate), times(vs, emit_rate))
        }

        {:ok, [down, leg]}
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

  defp observable(kind, legs, %{atmosphere: atm} = s) when not is_nil(atm) do
    Enum.reduce_while(legs, {:ok, [0.0]}, fn leg, {:ok, [acc]} ->
      sine = dot(leg.unit, leg.up)

      if value(sine) <= 0 do
        {:halt, {:invalid, :troposphere_below_horizon}}
      else
        spin = times(cross(s.omega, leg.up), Map.get(leg, :tag_rate, 1.0))

        ds =
          add(
            divide(sub(dot(leg.relative_velocity, leg.up), mul(sine, leg.rate)), leg.length),
            dot(leg.unit, spin)
          )

        {delay, rate} = Atmosphere.delay(atm, sine, ds)

        contribution =
          if kind == :range_rate, do: add(leg.rate, rate), else: add(leg.length, delay)

        {:cont, {:ok, [add(acc, contribution)]}}
      end
    end)
  end

  defp observable(kind, legs, _) do
    field = if kind == :range_rate, do: :rate, else: :length
    {:ok, [Enum.reduce(legs, 0.0, fn leg, acc -> add(acc, Map.fetch!(leg, field)) end)]}
  end

  defp seed({x, y, z}, i), do: {variable(x, i), variable(y, i + 1), variable(z, i + 2)}
end
