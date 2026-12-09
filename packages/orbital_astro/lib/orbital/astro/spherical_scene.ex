defmodule Orbital.Astro.SphericalScene do
  @moduledoc """
  Shared spherical-body surface geometry for illumination and imaging models.

  The central body, inertial frame, time scale, and environment provider are
  explicit. Target coordinates are spherical/geocentric latitude and longitude.
  Solar directions are treated as parallel rays; eclipse is a cylindrical
  point-Sun approximation. No terrain, refraction, ellipsoid, or penumbra model.
  """
  alias Orbital.Foundation.{CentralBody, Frame, StateVector, SurfaceSite, Vector3}
  alias Orbital.Foundation.Arguments

  @enforce_keys [:body, :frame, :time_scale, :environment_provider, :environment_config]
  defstruct @enforce_keys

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
  def environment_at(%__MODULE__{} = scene, %StateVector{} = state) do
    cond do
      not Frame.compatible?(state.frame, scene.frame) ->
        {:error, :scene_frame_mismatch}

      state.epoch.scale != scene.time_scale ->
        {:error, :scene_time_scale_mismatch}

      Vector3.norm(state.position_km) <= scene.body.equatorial_radius_km ->
        {:error, :spacecraft_inside_reference_body}

      true ->
        with {:ok, environment} <-
               scene.environment_provider.at(state.epoch, scene.environment_config) do
          unless Frame.compatible?(environment.frame, scene.frame) and
                   environment.epoch == state.epoch,
                 do:
                   raise(ArgumentError, "environment frame/epoch does not match requested scene")

          {:ok,
           %{
             environment
             | sun_direction:
                 Arguments.unit!(environment.sun_direction, "environment sun direction"),
               rotation_angle_rad:
                 Arguments.number!(
                   environment.rotation_angle_rad,
                   "environment rotation angle",
                   -1.0e15,
                   1.0e15
                 )
           }}
        end
    end
  end

  def at(%__MODULE__{} = scene, %StateVector{} = state, %SurfaceSite{} = target) do
    with {:ok, env} <- environment_at(scene, state) do
      geometry(
        state.position_km,
        env.sun_direction,
        env.rotation_angle_rad,
        site_constants(scene, target)
      )
    end
  end

  @doc "Evaluate up to 64 ordered states at one site. The packed rows use km, unit Sun vectors and radians."
  def at_many(%__MODULE__{} = scene, states, %SurfaceSite{} = target) when length(states) <= 64 do
    constants = site_constants(scene, target)

    Enum.reduce_while(states, {:ok, []}, fn state, {:ok, rows} ->
      case environment_at(scene, state) do
        {:ok, env} ->
          {x, y, z} = state.position_km
          {sx, sy, sz} = env.sun_direction

          row =
            <<x::float-64, y::float-64, z::float-64, sx::float-64, sy::float-64, sz::float-64,
              env.rotation_angle_rad::float-64>>

          {:cont, {:ok, [row | rows]}}

        error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, rows} ->
        packed = rows |> Enum.reverse() |> IO.iodata_to_binary()

        scenes =
          for <<x::float-64, y::float-64, z::float-64, sx::float-64, sy::float-64, sz::float-64,
                rotation::float-64 <- packed>> do
            {:ok, value} = geometry({x, y, z}, {sx, sy, sz}, rotation, constants)
            value
          end

        {:ok, scenes}

      error ->
        error
    end
  end

  defp site_constants(scene, target) do
    phi = radians(target.latitude_deg)
    radius = scene.body.equatorial_radius_km

    {:math.cos(phi), :math.sin(phi), radians(target.longitude_deg), radius + target.altitude_km,
     radius}
  end

  defp geometry(
         position,
         sun,
         rotation,
         {cos_lat, sin_lat, longitude, ground_radius, body_radius}
       ) do
    lambda = longitude + rotation

    up =
      {cos_lat * :math.cos(lambda), cos_lat * :math.sin(lambda), sin_lat}

    ground = Vector3.scale(up, ground_radius)
    to_spacecraft = Vector3.subtract(position, ground)
    range = Vector3.norm(to_spacecraft)
    if range <= 0, do: raise(ArgumentError, "zero target slant range")
    elevation = degrees(:math.asin(clamp(Vector3.dot(to_spacecraft, up) / range)))
    direction = Vector3.scale(to_spacecraft, -1.0 / range)
    nadir = Arguments.unit!(Vector3.scale(position, -1), "nadir")
    axial = Vector3.dot(position, sun)
    perpendicular = Vector3.subtract(position, Vector3.scale(sun, axial))

    {:ok,
     %{
       elevation_deg: elevation,
       slant_range_km: range,
       target_direction: direction,
       target_sun_elevation_deg: degrees(:math.asin(clamp(Vector3.dot(up, sun)))),
       spacecraft_sunlit?: not (axial < 0 and Vector3.norm(perpendicular) < body_radius),
       off_nadir_deg: degrees(:math.acos(clamp(Vector3.dot(direction, nadir)))),
       sun_direction: sun
     }}
  end

  def describe(scene, target) do
    SurfaceSite.new!(target.id, target.latitude_deg, target.longitude_deg,
      altitude_km: target.altitude_km,
      minimum_elevation_deg: target.minimum_elevation_deg
    )

    Arguments.number!(target.altitude_km, "target altitude", 0, 1.0e6)

    %{
      "geometry_model" => "spherical_rotating_body_parallel_sun_cylindrical_shadow",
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
        "spherical surface",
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
