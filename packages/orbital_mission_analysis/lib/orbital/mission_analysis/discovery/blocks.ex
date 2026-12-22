defmodule Orbital.MissionAnalysis.Discovery.Blocks do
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
        sun_fixed = SphericalScene.fixed(env, sun)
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
