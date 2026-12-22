defmodule Orbital.Imager.Discovery do
  @moduledoc "Reject impossible blocks using enclosures of position and Sun direction."
  @behaviour Orbital.MissionAnalysis.Discovery
  alias Orbital.MissionAnalysis.Discovery.Blocks
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Astro.SphericalScene
  def prepare(_, _, _, _), do: nil
  def native, do: nil

  def filter(%{prepared_site: {up, ground, _}} = s, _) do
    elev = :math.sin(SphericalScene.radians(s.min_elevation))
    daylight = :math.sin(SphericalScene.radians(s.min_sun_elevation))
    nadir = :math.cos(SphericalScene.radians(s.max_off_nadir))

    possible = fn
      nil ->
        true

      {p, d, sun, drift, _} ->
        line = V.subtract(p, ground)
        range = V.norm(line)
        radius = V.norm(p)
        # Both vectors in the off-nadir dot product move by the same delta.
        # Bound its linear term by Cauchy-Schwarz and the quadratic by d².
        V.dot(up, sun) + drift + 1.0e-11 >= daylight and
          V.dot(up, line) + d + 1.0e-6 >= elev * max(0, range - d) and
          V.dot(p, line) + d * (radius + range + d) + 1.0e-4 >=
            nadir * max(0, radius - d) * max(0, range - d)
    end

    fn levels, spans -> Blocks.filter(levels, spans, possible) end
  end

  def filter(_, _), do: nil
end
