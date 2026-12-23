defmodule Orbital.Astro.OrbitDesign do
  @moduledoc "First-order circular J2 sun-synchronous orbit estimates, with explicit inputs."
  alias Orbital.Foundation.Arguments

  def sun_synchronous_inclination_deg!(body, altitude_km, solar_year_s) do
    altitude = Arguments.positive!(altitude_km, "altitude_km")
    year = Arguments.positive!(solar_year_s, "solar_year_s")
    Arguments.positive!(body.equatorial_radius_km, "body radius")
    Arguments.positive!(body.mu_km3_s2, "body gravitational parameter")
    Arguments.positive!(body.j2, "body J2")
    if body.j2 <= 0, do: raise(ArgumentError, "positive J2 required for this orbit estimate")
    a = body.equatorial_radius_km + altitude
    n = :math.sqrt(body.mu_km3_s2 / :math.pow(a, 3))

    cosine =
      -(2 * :math.pi() / year) / (1.5 * body.j2 * n * :math.pow(body.equatorial_radius_km / a, 2))

    if abs(cosine) > 1, do: raise(ArgumentError, "no circular sun-synchronous solution")
    :math.acos(cosine) * 180 / :math.pi()
  end

  def raan_deg!(sun_direction, local_time_ascending_node_h) do
    {x, y, _} = Arguments.unit!(sun_direction, "sun_direction")
    hour = Arguments.number!(local_time_ascending_node_h, "local_time_ascending_node_h", 0, 24)
    angle = :math.atan2(y, x) * 180 / :math.pi() + 15 * (hour - 12)
    wrap_deg(angle)
  end

  @doc "Reduce an angle to [0, 360), including roundoff at the zero meridian."
  def wrap_deg(angle) do
    wrapped = angle - 360 * :math.floor(angle / 360)
    if wrapped >= 360 or wrapped < 0, do: 0.0, else: wrapped
  end
end
