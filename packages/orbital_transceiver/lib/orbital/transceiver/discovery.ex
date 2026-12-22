defmodule Orbital.Transceiver.Discovery do
  @moduledoc "Necessary elevation, peak-budget range and antenna coverage bounds."
  @behaviour Orbital.MissionAnalysis.Discovery
  alias Orbital.MissionAnalysis.Discovery.Blocks
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Astro.SphericalScene

  def prepare(_, _, _, _), do: nil
  def native, do: nil
  def filter(%{coupling: c}, _) when c == 0, do: fn _, _ -> [] end

  def filter(%{prepared_site: {up, ground, _}} = s, _) do
    elev = :math.sin(SphericalScene.radians(s.min_elevation))
    limit = s.steering + s.cap
    cosine = :math.cos(SphericalScene.radians(limit))

    possible = fn
      nil ->
        true

      {p, d, _, _, _} ->
        line = V.subtract(p, ground)
        range = V.norm(line)
        near = max(0, range - d)
        radius = V.norm(p)
        # Position and sight line share one displacement. Bound the two
        # linear dot-product terms and the quadratic term by their norms.
        (s.max_range == :unbounded or near <= s.max_range + 1.0e-6) and
          V.dot(up, line) + d + 1.0e-6 >= elev * near and
          (limit >= 90 or
             V.dot(p, line) + d * (radius + range + d) + 1.0e-4 >=
               cosine * max(0, radius - d) * near)
    end

    fn levels, spans -> Blocks.filter(levels, spans, possible) end
  end

  def filter(_, _), do: nil
end
