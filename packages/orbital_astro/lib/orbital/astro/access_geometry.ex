defmodule Orbital.Astro.AccessGeometry do
  @moduledoc "Spherical surface-site elevation in terrestrial coordinates."
  alias Orbital.Astro.EarthOrientation
  alias EarthOrientation.{Timeline, Matrix}
  alias Orbital.Foundation.{CentralBody, SurfaceSite, StateVector, Vector3}

  def assumptions(source \\ :nominal) do
    Map.merge(
      %{interpolation: :sample_based, refraction: :none, terrain_mask: :none},
      orientation_assumptions(source)
    )
  end

  defp orientation_assumptions(:synthetic),
    do: %{
      geometry_model: :simplified_spherical_earth_rotation,
      earth_rotation_rate_rad_s: 7.2921150e-5
    }

  defp orientation_assumptions(%Timeline{source: source}), do: orientation_assumptions(source)

  defp orientation_assumptions(source),
    do: %{
      geometry_model: :spherical_earth_iau_2006_2000a_cio,
      earth_orientation: Timeline.describe(source)
    }

  def site(%SurfaceSite{} = site, %CentralBody{} = body) do
    up = geodetic_unit_vector(site)
    {up, Vector3.scale(up, body.equatorial_radius_km + site.altitude_km)}
  end

  def elevation_deg(%StateVector{} = state, %SurfaceSite{} = site, %CentralBody{} = body) do
    {:ok, elevation} = elevation(state, site(site, body), Timeline.nominal())
    elevation
  end

  def elevation(%StateVector{} = state, constants, :synthetic) do
    fixed =
      Matrix.rotate(Matrix.rz(7.2921150e-5 * state.epoch.seconds_since_j2000), state.position_km)

    {:ok, fixed_elevation(fixed, constants)}
  end

  def elevation(%StateVector{} = state, constants, %Timeline{} = timeline) do
    with {:ok, r} <- Timeline.rotation_at(timeline, state.epoch, state.frame) do
      {:ok, fixed_elevation(EarthOrientation.position(r, state.position_km, :forward), constants)}
    end
  end

  defp fixed_elevation(fixed, {up, ground}) do
    ray = Vector3.subtract(fixed, ground)
    distance = Vector3.norm(ray)

    if distance == 0,
      do: 90.0,
      else: radians_to_degrees(:math.asin(clamp(Vector3.dot(ray, up) / distance, -1.0, 1.0)))
  end

  def visible?(state, site, body),
    do: elevation_deg(state, site, body) >= site.minimum_elevation_deg

  defp geodetic_unit_vector(station) do
    latitude_rad = degrees_to_radians(station.latitude_deg)
    longitude_rad = degrees_to_radians(station.longitude_deg)
    cos_latitude = :math.cos(latitude_rad)

    {
      cos_latitude * :math.cos(longitude_rad),
      cos_latitude * :math.sin(longitude_rad),
      :math.sin(latitude_rad)
    }
  end

  defp degrees_to_radians(degrees), do: degrees * :math.pi() / 180.0
  defp radians_to_degrees(radians), do: radians * 180.0 / :math.pi()
  defp clamp(value, min, _max) when value < min, do: min
  defp clamp(value, _min, max) when value > max, do: max
  defp clamp(value, _min, _max), do: value
end
