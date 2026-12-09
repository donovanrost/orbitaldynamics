defmodule Orbital.Astro.AccessGeometry do
  @moduledoc "Spherical surface-site elevation in terrestrial coordinates."
  alias Orbital.Astro.EarthOrientation
  alias EarthOrientation.{Timeline, Matrix}
  alias Orbital.Foundation.{CentralBody, SurfaceSite, StateVector, Vector3}

  defmodule Samples do
    @moduledoc "Terrestrial positions for trajectory anchors, paired with their orientation source."
    @enforce_keys [:orientation, :positions]
    defstruct @enforce_keys
  end

  @doc "Rotate trajectory anchors once for use by any number of surface sites."
  def prepare_samples(orientation, states) do
    with {:ok, source} <- Timeline.for_states(orientation, states) do
      positions =
        Map.new(states, fn state -> {position_key(state), fixed_position(state, source)} end)

      {:ok, %Samples{orientation: source, positions: positions}}
    end
  end

  def for_states(source, states, opts \\ [])
  def for_states(%Samples{} = samples, _, _), do: {:ok, samples}
  def for_states(source, states, opts), do: Timeline.for_states(source, states, opts)

  # Include the inertial position: a different trajectory may visit the same epoch.
  defp position_key(state), do: {state.epoch, state.frame, state.position_km}

  def assumptions(source \\ :nominal) do
    Map.merge(
      %{interpolation: :sample_based, refraction: :none, terrain_mask: :none},
      orientation_assumptions(source)
    )
  end

  defp orientation_assumptions(%Samples{orientation: source}), do: orientation_assumptions(source)

  defp orientation_assumptions(:synthetic),
    do: %{
      geometry_model: :simplified_spherical_earth_rotation,
      earth_rotation_rate_rad_s: 7.2921150e-5
    }

  defp orientation_assumptions(source),
    do: %{
      geometry_model: :spherical_earth_iau_2006_2000a_cio,
      earth_orientation: Timeline.describe(source)
    }

  def site(%SurfaceSite{} = site, %CentralBody{} = body) do
    up = geodetic_unit_vector(site)
    {up, Vector3.scale(up, body.equatorial_radius_km + site.altitude_km)}
  end

  def elevation(%StateVector{} = state, constants, source) do
    with {:ok, fixed} <- fixed_position(state, source),
         do: {:ok, fixed_elevation(fixed, constants)}
  end

  defp fixed_position(state, %Samples{} = samples) do
    case Map.fetch(samples.positions, position_key(state)) do
      {:ok, result} -> result
      :error -> fixed_position(state, samples.orientation)
    end
  end

  defp fixed_position(state, :synthetic) do
    {:ok,
     Matrix.rotate(Matrix.rz(7.2921150e-5 * state.epoch.seconds_since_j2000), state.position_km)}
  end

  defp fixed_position(state, %Timeline{} = timeline) do
    with {:ok, r} <- Timeline.rotation_at(timeline, state.epoch, state.frame),
         do: {:ok, EarthOrientation.position(r, state.position_km, :forward)}
  end

  def fixed_elevation(fixed, {up, ground}) do
    ray = Vector3.subtract(fixed, ground)
    distance = Vector3.norm(ray)

    if distance == 0,
      do: 90.0,
      else: radians_to_degrees(:math.asin(clamp(Vector3.dot(ray, up) / distance, -1.0, 1.0)))
  end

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
