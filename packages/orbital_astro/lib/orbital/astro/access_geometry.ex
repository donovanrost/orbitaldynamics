defmodule Orbital.Astro.AccessGeometry do
  @moduledoc "Geodetic surface-site elevation in terrestrial coordinates."
  alias Orbital.Astro.{EarthOrientation, Topocentric}
  alias EarthOrientation.{Timeline, Matrix}
  alias Orbital.Foundation.{CentralBody, Ellipsoid, SurfaceSite, StateVector}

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

  def assumptions(source \\ :nominal)
  def assumptions(:synthetic), do: legacy_sphere_assumptions()
  def assumptions(source), do: assumptions(source, CentralBody.earth())

  def assumptions(source, body) do
    shape = CentralBody.surface(body)
    orientation = orientation_assumptions(source)

    if orientation.geometry_model == :constant_earth_rotation and shape.f == 0 do
      legacy_sphere_assumptions()
    else
      Map.merge(orientation, %{
        site_surface: Orbital.Foundation.Ellipsoid.describe(shape),
        interpolation: :sample_based,
        refraction: :none,
        terrain_mask: :none
      })
    end
  end

  defp legacy_sphere_assumptions do
    %{
      geometry_model: :simplified_spherical_earth_rotation,
      earth_rotation_rate_rad_s: 7.2921150e-5,
      interpolation: :sample_based,
      refraction: :none,
      terrain_mask: :none
    }
  end

  defp orientation_assumptions(%Samples{orientation: source}), do: orientation_assumptions(source)

  defp orientation_assumptions(:synthetic),
    do: %{
      geometry_model: :constant_earth_rotation,
      earth_rotation_rate_rad_s: 7.2921150e-5
    }

  defp orientation_assumptions(source),
    do: %{
      geometry_model: :iau_2006_2000a_cio,
      earth_orientation: Timeline.describe(source)
    }

  def site(%SurfaceSite{} = site, %CentralBody{} = body) do
    Ellipsoid.site(
      CentralBody.surface(body),
      site.latitude_deg,
      site.longitude_deg,
      site.altitude_km
    )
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

  defdelegate fixed_elevation(fixed, constants), to: Topocentric
end
