defmodule Orbital.MissionReference.ReferenceResolution.CoarseIllumination do
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.Vector3, as: V

  # For linear v(t), |d(v/|v|)/dt| <= |v'|/min|v|. The reverse triangle
  # inequality bounds that denominator for every point between source knots.
  def sun_rate(samples) do
    samples
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.reduce_while(0.0, fn [a, b], rate ->
      delta = V.norm(V.subtract(b.sun_position_km, a.sun_position_km))
      lower = max(V.norm(a.sun_position_km), V.norm(b.sun_position_km)) - delta

      if lower > 1.0,
        do: {:cont, max(rate, delta / lower / (b.seconds_since_j2000 - a.seconds_since_j2000))},
        else: {:halt, nil}
    end)
  end

  def block({a, b, center, reach}, {_a, _b, p, d}, scene, state, rotation_rate, sun_rate)
      when is_tuple(center) and is_number(sun_rate) do
    case SphericalScene.environment_at(scene, state) do
      {:ok, env} ->
        sun = env.sun_direction
        {x, y, z} = sun
        c = :math.cos(env.rotation_angle_rad)
        s = :math.sin(env.rotation_angle_rad)
        sun_fixed = {c * x + s * y, -s * x + c * y, z}
        sun_motion = sun_rate * (b - a) + 1.0e-12
        # Both the axial projection and perpendicular distance can change by
        # at most |delta p| + |p_at_start|*|delta sun| for unit Sun directions.
        drift = d + V.norm(p) * sun_motion + 1.0e-6

        shadow =
          V.dot(p, sun) + drift < 0 and
            V.norm(V.cross(p, sun)) + drift < scene.body.equatorial_radius_km

        {a, b, {center, reach, sun_fixed, sun_motion + rotation_rate * (b - a), shadow}}

      _ ->
        {a, b, nil}
    end
  end

  def block({a, b, _, _}, _, _, _, _, _), do: {a, b, nil}

  def intervals(levels, spans, session), do: filter(levels, spans, predicate(session))

  def predicate(session) do
    target = session.target
    phi = SphericalScene.radians(target.latitude_deg)
    lon = SphericalScene.radians(target.longitude_deg)
    up = {:math.cos(phi) * :math.cos(lon), :math.cos(phi) * :math.sin(lon), :math.sin(phi)}
    ground = V.scale(up, session.scene.body.equatorial_radius_km)

    min_elev =
      :math.sin(SphericalScene.radians(max(session.solar_angle / 2, session.min_elevation)))

    max_sun = :math.sin(SphericalScene.radians(session.max_sun_elevation))
    slope = 2000 * :math.tan(SphericalScene.radians(session.solar_angle) / 2)
    min_incidence_cos = :math.cos(SphericalScene.radians(session.max_incidence))
    max_power = session.solar_flux * session.area * session.reflectivity * session.transmission

    target_diameter = 2000 * session.target_radius
    dimension = session.dimension
    min_irradiance = session.min_irradiance

    fn
      nil ->
        true

      {_, _, _, _, true} ->
        false

      {center, reach, sun, sun_motion, false} ->
        to_sat = V.subtract(center, ground)
        distance = V.norm(to_sat)
        lower = max(0.0, distance - reach - 1.0e-6)
        upper = V.dot(to_sat, up) + reach + 1.0e-6
        min_diameter = slope * lower
        ground_cos = if lower > 0, do: min(1.0, max(0.0, upper / lower)), else: 1.0

        # The mirror bisects the Sun and target rays. Along the position ball,
        # normalization has derivative norm at most 1/lower.
        incidence_cos =
          if lower > 0 do
            dot_upper = -V.dot(to_sat, sun) / distance + reach / lower + sun_motion + 1.0e-11
            :math.sqrt(max(0.0, min(1.0, (1.0 + dot_upper) / 2)))
          else
            1.0
          end

        diameter_upper = slope * (distance + reach + 1.0e-6)

        incidence_cos + 1.0e-10 >= min_incidence_cos and
          diameter_upper >= target_diameter - 1.0e-6 and
          0.05 * diameter_upper >= dimension - 1.0e-6 and
          upper >= min_elev * lower - 1.0e-7 and V.dot(up, sun) - sun_motion <= max_sun + 1.0e-11 and
          max_power * ground_cos * (incidence_cos + 1.0e-10) * (1 + 1.0e-10) >=
            min_irradiance * :math.pi() * :math.pow(min_diameter / 2, 2)
    end
  end

  def filter(levels, spans, possible) do
    Enum.reduce(levels, spans, fn blocks, candidates ->
      Enum.reduce(candidates, [], fn {a, b}, acc ->
        collect(blocks, first(blocks, a, 0, tuple_size(blocks)), a, b, possible, acc)
      end)
      |> Enum.reverse()
    end)
  end

  defp first(_, _, i, i), do: i

  defp first(blocks, t, lo, hi) do
    mid = div(lo + hi, 2)

    if elem(elem(blocks, mid), 1) <= t,
      do: first(blocks, t, mid + 1, hi),
      else: first(blocks, t, lo, mid)
  end

  defp collect(blocks, i, _, _, _, acc) when i >= tuple_size(blocks), do: acc

  defp collect(blocks, i, a, b, possible, acc) do
    {start, stop, data} = elem(blocks, i)

    if start >= b do
      acc
    else
      l = max(a, start)
      r = min(b, stop)

      acc =
        if possible.(data) do
          case acc do
            [{left, ^l} | rest] -> [{left, r} | rest]
            _ -> [{l, r} | acc]
          end
        else
          acc
        end

      collect(blocks, i + 1, a, b, possible, acc)
    end
  end
end
