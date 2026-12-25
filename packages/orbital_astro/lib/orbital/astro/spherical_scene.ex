defmodule Orbital.Astro.SphericalScene do
  @moduledoc """
  Shared spherical-body surface geometry for illumination and imaging models.

  The central body, inertial frame, time scale, and environment provider are
  explicit. Target coordinates are geodetic on the body’s reference ellipsoid.
  Solar directions are treated as parallel rays; eclipse is a cylindrical
  point-Sun approximation. The shadow uses a spherical occulting body.
  """
  alias Orbital.Foundation.{CentralBody, Frame, StateVector, SurfaceSite, Vector3}
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.Arguments

  @enforce_keys [:body, :frame, :time_scale, :environment_provider, :environment_config]
  defstruct @enforce_keys ++ [moon: nil]

  @doc "Attach a caller-prepared geometric Moon ephemeris (301 relative to 399, :eci_j2000)."
  def with_moon!(%__MODULE__{} = scene, prepared) do
    unless scene.body.name == :earth and
             Frame.compatible?(scene.frame, Frame.earth_inertial_j2000()),
           do: raise(ArgumentError, "lunar geometry requires an Earth-centred EME2000 scene")

    %{scene | moon: Orbital.Astro.Environment.Moon.new!(prepared, scene.time_scale)}
  end

  def new!(%CentralBody{} = body, %Frame{} = frame, scale, {provider, config}) do
    Arguments.positive!(body.equatorial_radius_km, "body radius")

    unless frame.center == body.name and frame.orientation != :body_fixed and
             scale in Orbital.Astro.Scenario.supported_time_scales(),
           do:
             raise(
               ArgumentError,
               "scene requires a matching inertial body frame and explicit time scale"
             )

    unless Code.ensure_loaded?(provider) and function_exported?(provider, :at, 2) and
             function_exported?(provider, :describe, 1),
           do: raise(ArgumentError, "scene environment must implement at/2 and describe/1")

    %__MODULE__{
      body: body,
      frame: frame,
      time_scale: scale,
      environment_provider: provider,
      environment_config: config
    }
  end

  @doc "Validates a state and returns normalized Sun and body-rotation inputs without a target."
  def environment_at(%__MODULE__{} = scene, %StateVector{} = state, mode \\ :state) do
    provider = scene.environment_provider

    sample =
      if mode == :position and function_exported?(provider, :geometry_at, 2),
        do: &provider.geometry_at/2,
        else: &provider.at/2

    with :ok <- validate_state(scene, state),
         {:ok, environment} <-
           sample.(state.epoch, scene.environment_config) do
      unless Frame.compatible?(environment.frame, scene.frame) and
               environment.epoch == state.epoch,
             do: raise(ArgumentError, "environment frame/epoch does not match requested scene")

      {:ok,
       environment
       |> Map.put(
         :sun_direction,
         Arguments.unit!(environment.sun_direction, "environment sun direction")
       )
       |> Map.put(:to_fixed, orientation(environment))}
    end
  end

  @doc "Check the spacecraft domain shared by sampled and bounded environment queries."
  def validate_state(%__MODULE__{} = scene, %StateVector{} = state) do
    cond do
      not Frame.compatible?(state.frame, scene.frame) ->
        {:error, :scene_frame_mismatch}

      state.epoch.scale != scene.time_scale ->
        {:error, :scene_time_scale_mismatch}

      Vector3.norm(state.position_km) <= scene.body.equatorial_radius_km ->
        {:error, :spacecraft_inside_reference_body}

      true ->
        :ok
    end
  end

  def orientation(%{to_fixed: matrix}), do: matrix

  def orientation(%{rotation_angle_rad: angle}),
    do: Matrix.rz(Arguments.number!(angle, "environment rotation angle", -1.0e15, 1.0e15))

  def fixed(env, v), do: Matrix.rotate(orientation(env), v)
  def inertial(env, v), do: Matrix.rotate(Matrix.transpose(orientation(env)), v)

  def at(%__MODULE__{} = scene, %StateVector{} = state, %SurfaceSite{} = target),
    do: at_site(scene, state, site_constants(scene, target), &inertial_geometry/2)

  @doc "Evaluate a surface model in terrestrial coordinates using the sample orientation."
  def at_fixed(scene, state, target, evaluate),
    do: at_site(scene, state, site_constants(scene, target), evaluate)

  def at_prepared(scene, state, constants),
    do: at_site(scene, state, constants, &inertial_geometry/2)

  def at_site(scene, state, constants, evaluate) do
    with {:ok, env} <- environment_at(scene, state),
         {:ok, g} <-
           geometry(fixed(env, state.position_km), fixed(env, env.sun_direction), constants) do
      {:ok, evaluate.(g, env)}
    end
  end

  defp inertial_geometry(g, env) do
    %{g | target_direction: inertial(env, g.target_direction), sun_direction: env.sun_direction}
  end

  def at_many(%__MODULE__{} = scene, states, %SurfaceSite{} = target) when length(states) <= 64 do
    site = site_constants(scene, target)

    Enum.reduce_while(states, {:ok, []}, fn state, {:ok, rows} ->
      case at_site(scene, state, site, &inertial_geometry/2) do
        {:ok, g} -> {:cont, {:ok, [g | rows]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      error -> error
    end
  end

  def site_constants(scene, target) do
    {up, origin} = Orbital.Astro.AccessGeometry.site(target, scene.body)
    {up, origin, scene.body.equatorial_radius_km}
  end

  @doc "Surface geometry for a prepared terrestrial position (km), unit Sun vector and site constants."
  def geometry(position, sun, {up, ground, body_radius}) do
    to_spacecraft = Vector3.subtract(position, ground)
    range = Vector3.norm(to_spacecraft)
    if range <= 0, do: raise(ArgumentError, "zero target slant range")
    elevation = degrees(:math.asin(clamp(Vector3.dot(to_spacecraft, up) / range)))
    direction = Vector3.scale(to_spacecraft, -1.0 / range)
    nadir = Arguments.unit!(Vector3.scale(position, -1), "nadir")

    {_, _, shadow_margin} =
      Orbital.Astro.Environment.Shadow.point_sun_cylinder(position, sun, body_radius)

    {:ok,
     %{
       elevation_deg: elevation,
       slant_range_km: range,
       target_direction: direction,
       target_sun_elevation_deg: degrees(:math.asin(clamp(Vector3.dot(up, sun)))),
       spacecraft_sunlit?: shadow_margin >= 0,
       point_sun_margin_km: shadow_margin,
       off_nadir_deg: degrees(:math.acos(clamp(Vector3.dot(direction, nadir)))),
       sun_direction: sun
     }}
  end

  def describe(scene, target) do
    SurfaceSite.new!(target.id, target.latitude_deg, target.longitude_deg,
      altitude_km: target.altitude_km,
      minimum_elevation_deg: target.minimum_elevation_deg
    )

    Arguments.number!(
      target.altitude_km,
      "target altitude",
      -scene.body.equatorial_radius_km,
      1.0e6
    )

    %{
      "geometry_model" => "rotating_body_parallel_sun_cylindrical_shadow",
      "site_surface" => Orbital.Foundation.Ellipsoid.describe(CentralBody.surface(scene.body)),
      "body" => Atom.to_string(scene.body.name),
      "radius_km" => scene.body.equatorial_radius_km,
      "frame" => Atom.to_string(scene.frame.name),
      "frame_orientation" => Atom.to_string(scene.frame.orientation),
      "time_scale" => Atom.to_string(scene.time_scale),
      "target" => %{
        "id" => to_string(target.id),
        "latitude_deg" => target.latitude_deg,
        "longitude_deg" => target.longitude_deg,
        "altitude_km" => target.altitude_km,
        "minimum_elevation_deg" => target.minimum_elevation_deg
      },
      "environment" => scene.environment_provider.describe(scene.environment_config),
      "known_limits" => [
        "spherical occulting body",
        "no terrain or refraction",
        "parallel solar rays",
        "no penumbra",
        "required pointing only; no achieved attitude prediction"
      ]
    }
  end

  def tracking_rate(nil, _direction, _epoch_s, _previous_epoch_s), do: nil

  def tracking_rate(previous_direction, direction, epoch_s, previous_epoch_s) do
    # atan2 is well-conditioned for small tracking angles as well as antipodes.
    angle =
      :math.atan2(
        Vector3.norm(Vector3.cross(previous_direction, direction)),
        Vector3.dot(previous_direction, direction)
      )

    degrees(angle) / (epoch_s - previous_epoch_s)
  end

  def metrics(scene) do
    %{
      "elevation_deg" => scene.elevation_deg,
      "slant_range_km" => scene.slant_range_km,
      "target_sun_elevation_deg" => scene.target_sun_elevation_deg,
      "spacecraft_sunlit" => scene.spacecraft_sunlit?,
      "off_nadir_deg" => scene.off_nadir_deg,
      "target_direction" => Tuple.to_list(scene.target_direction)
    }
  end

  def radians(degrees), do: degrees * :math.pi() / 180.0
  def degrees(radians), do: radians * 180.0 / :math.pi()
  def clamp(value), do: max(-1.0, min(1.0, value))
end
