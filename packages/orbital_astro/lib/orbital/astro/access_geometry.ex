defmodule Orbital.Astro.AccessGeometry do
  @moduledoc "Geodetic surface-site elevation in body-fixed coordinates."
  alias Orbital.Astro.{EarthOrientation, Topocentric}
  alias Orbital.Astro.FrameTransform
  alias FrameTransform.Context
  alias Orbital.Foundation.Frame
  @fixed [Frame.moon_me(), Frame.moon_pa(), Frame.iau_moon(), Frame.itrf()]
  alias EarthOrientation.{Timeline, Matrix}
  alias Orbital.Foundation.{CentralBody, Ellipsoid, SurfaceSite, StateVector}

  @doc false
  def synthetic_rate_rad_s, do: 7.2921150e-5

  defmodule Samples do
    @moduledoc "Terrestrial positions for trajectory anchors, paired with their orientation source."
    @enforce_keys [:orientation, :positions]
    defstruct @enforce_keys
  end

  @doc "Rotate trajectory anchors once for use by any number of surface sites."
  def prepare_samples(orientation, states) do
    with {:ok, source} <- for_states(orientation, states) do
      positions =
        Map.new(states, fn state -> {position_key(state), fixed_position(state, source)} end)

      {:ok, %Samples{orientation: source, positions: positions}}
    end
  end

  def for_states(source, states, opts \\ [])
  def for_states(%Samples{} = samples, _, _), do: {:ok, samples}
  def for_states({frame, %Context{}} = source, _, _) when frame in @fixed, do: {:ok, source}
  def for_states(source, states, opts), do: Timeline.for_states(source, states, opts)

  @doc "Select an explicit fixed frame and context or an Earth orientation timeline."
  def for_site(body, states, opts) do
    case {Keyword.fetch(opts, :site_orientation), Keyword.fetch(opts, :earth_orientation)} do
      {{:ok, {%Frame{center: center} = f, %Context{}} = source}, :error}
      when center == body.name and f in @fixed ->
        {:ok, source}

      {:error, _} when body.name == :earth ->
        for_states(Keyword.get(opts, :earth_orientation, :nominal), states, opts)

      _ ->
        {:error, {:invalid_option, :site_orientation}}
    end
  end

  # Include the inertial position: a different trajectory may visit the same epoch.
  defp position_key(state), do: {state.epoch, state.frame, state.position_km}

  def assumptions(source, body) do
    Map.merge(orientation_assumptions(source), %{
      site_surface: Ellipsoid.describe(CentralBody.surface(body)),
      interpolation: :sample_based,
      refraction: :none,
      terrain_mask: :none
    })
  end

  defp orientation_assumptions(%Samples{orientation: source}), do: orientation_assumptions(source)

  defp orientation_assumptions({frame, %Context{} = context}),
    do: %{
      geometry_model: :geometric_frame_graph,
      site_frame: frame.name,
      frame_sources: Context.describe(context)
    }

  defp orientation_assumptions(:synthetic),
    do: %{
      geometry_model: :constant_earth_rotation,
      earth_rotation_rate_rad_s: synthetic_rate_rad_s()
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

  @doc "Elevation in degrees and its position gradient in the state frame (degrees/km)."
  def elevation_gradient(state, constants, %Samples{orientation: source}),
    do: elevation_gradient(state, constants, source)

  def elevation_gradient(state, {up, origin} = constants, source) do
    alias Orbital.Foundation.Vector3, as: V

    with {:ok, fixed, back} <- rotation(state, source) do
      ray = V.subtract(fixed, origin)
      range = V.norm(ray)
      horizontal = V.norm(V.cross(up, ray))

      if horizontal <= 4 * 2.220446049250313e-16 * max(range, V.norm(origin)) do
        {:error, :undefined_gradient}
      else
        # Project the vertical onto the plane normal to the line of sight.
        normal = V.subtract(up, V.scale(ray, V.dot(ray, up) / (range * range)))
        gradient = back.(V.scale(normal, 180 / (:math.pi() * horizontal)))
        {:ok, fixed_elevation(fixed, constants), gradient}
      end
    end
  end

  defp rotation(state, :synthetic) do
    r = Matrix.rz(synthetic_rate_rad_s() * Orbital.Foundation.Epoch.to_seconds(state.epoch))
    {:ok, Matrix.rotate(r, state.position_km), &Matrix.rotate(Matrix.transpose(r), &1)}
  end

  defp rotation(state, {frame, %Context{} = context}) do
    with {:ok, t} <- FrameTransform.prepare(state.frame, frame, state.epoch, context),
         do:
           {:ok, FrameTransform.position(t, state.position_km),
            &Matrix.rotate(Matrix.transpose(t.matrix), &1)}
  end

  defp rotation(state, %Timeline{} = timeline) do
    with {:ok, r} <- Timeline.position_at(timeline, state.epoch, state.frame),
         do:
           {:ok, EarthOrientation.position(r, state.position_km, :forward),
            &EarthOrientation.position(r, &1, :inverse)}
  end

  defp fixed_position(state, %Samples{} = samples) do
    case Map.fetch(samples.positions, position_key(state)) do
      {:ok, result} -> result
      :error -> fixed_position(state, samples.orientation)
    end
  end

  defp fixed_position(state, {frame, %Context{} = context}) do
    with {:ok, t} <- FrameTransform.prepare(state.frame, frame, state.epoch, context),
         do: {:ok, FrameTransform.position(t, state.position_km)}
  end

  defp fixed_position(state, :synthetic) do
    {:ok,
     Matrix.rotate(
       Matrix.rz(synthetic_rate_rad_s() * Orbital.Foundation.Epoch.to_seconds(state.epoch)),
       state.position_km
     )}
  end

  defp fixed_position(state, %Timeline{} = timeline) do
    with {:ok, r} <- Timeline.position_at(timeline, state.epoch, state.frame),
         do: {:ok, EarthOrientation.position(r, state.position_km, :forward)}
  end

  defdelegate fixed_elevation(fixed, constants), to: Topocentric
end
