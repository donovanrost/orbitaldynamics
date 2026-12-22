defmodule Orbital.Reflector.Models.Illumination.Discovery.CoarseIllumination do
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.Vector3, as: V

  def predicate(session) do
    {up, ground, _} = session.prepared_site

    min_elev =
      :math.sin(SphericalScene.radians(max(session.solar_angle / 2, session.min_elevation)))

    max_sun = :math.sin(SphericalScene.radians(session.max_sun_elevation))
    slope = 2000 * :math.tan(SphericalScene.radians(session.solar_angle) / 2)
    min_incidence_cos = :math.cos(SphericalScene.radians(session.max_incidence))

    dimension = session.dimension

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
          0.05 * diameter_upper >= dimension - 1.0e-6 and
          upper >= min_elev * lower - 1.0e-7 and V.dot(up, sun) - sun_motion <= max_sun + 1.0e-11
    end
  end
end
