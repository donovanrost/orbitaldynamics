defmodule Orbital.Reflector.Path.Checks.ReflectedBeam do
  @moduledoc "Ideal reflected solar cone and conservative geodesic exclusion bounds; no delivered-flux prediction."
  @behaviour Orbital.MissionAnalysis.Path.Check
  alias Orbital.{Reflector.Path.BeamIntervals, MissionAnalysis.Path.CheckResult}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Foundation.Arguments
  alias Orbital.Astro.{SphericalScene, SurfaceCap}
  alias Orbital.Foundation.{CentralBody, Ellipsoid}
  alias Orbital.MissionAnalysis.Support, as: S
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.MissionAnalysis.Path.Result

  @impl true
  def id, do: "mission_analysis.path_check.reflected_beam"

  @guard_deg 1.0e-8

  @doc false
  def guard_deg, do: @guard_deg

  # Proved-interval evidence only covers a reflecting mirror.
  @impl true
  def interval_proof_applies?(mode),
    do: get_in(mode, ["parameters", "optical_behavior"]) == "reflecting"

  # Beam-miss proofs over fixed holds, consumed by the reference screening.
  @impl true
  def interval_proofs(cache, asset, plan, mode),
    do: [
      {"beam_interval_proofs", "beam_interval_proof_index",
       Orbital.MissionAnalysis.Budget.time_stage("beam_certificate", fn ->
         proof = BeamIntervals.prepare(cache, asset, plan, mode)
         Orbital.MissionAnalysis.Budget.count_stage("beam_certificate_count", length(proof))
         proof
       end)}
    ]

  def validate_mount!(config, mounts) do
    if mount = mounts[Orbital.Reflector.Models.Illumination] do
      axis = Orbital.Attitude.Alignment.boresight(mount["body_to_payload_quaternion"])
      normal = Arguments.unit!(config["mirror_normal_body"], "mirror normal")

      if Orbital.Foundation.Vector3.norm(Orbital.Foundation.Vector3.subtract(axis, normal)) >
           1.0e-10,
         do: raise(ArgumentError, "mirror normal contradicts payload mount")
    end

    :ok
  end

  @impl true
  def prepare(_asset, %SphericalScene{} = scene, config) do
    S.fields!(
      config,
      ~w(mirror_normal_body back_face_behavior solar_angular_radius_deg beam_padding_deg exclusion_regions),
      "reflected-beam rule"
    )

    normal = Arguments.unit!(config["mirror_normal_body"], "mirror normal")

    back = config["back_face_behavior"]

    unless back in ~w(unknown non_reflecting_by_assumption two_sided_reflecting_by_assumption),
      do: raise(ArgumentError, "explicit back-face behavior required")

    solar =
      Arguments.number!(
        config["solar_angular_radius_deg"],
        "solar_angular_radius_deg",
        0.000001,
        10
      )

    padding = Arguments.number!(config["beam_padding_deg"], "beam_padding_deg", 0, 10)
    regions = config["exclusion_regions"]

    # An empty list is an explicit statement that nothing on the ground is kept out.
    unless is_list(regions) and length(regions) in 0..100,
      do: raise(ArgumentError, "0..100 exclusion regions required")

    surface = SurfaceCap.new(CentralBody.surface(scene.body))

    regions =
      Enum.map(regions, fn r ->
        S.fields!(r, ~w(id latitude_deg longitude_deg radius_km), "exclusion region")

        lat = Arguments.number!(r["latitude_deg"], "latitude_deg", -90, 90)
        lon = Arguments.number!(r["longitude_deg"], "longitude_deg", -180, 180)
        radius = Arguments.number!(r["radius_km"], "radius_km", 0, :math.pi() * surface.a)
        Map.put(SurfaceCap.disk(surface, lat, lon, radius), :id, Arguments.id!(r["id"]))
      end)

    if length(Enum.uniq_by(regions, & &1.id)) != length(regions),
      do: raise(ArgumentError, "duplicate exclusion region IDs")

    {:ok,
     %{
       scene: scene,
       surface: surface,
       normal: normal,
       back: back,
       solar: solar,
       cone: solar + padding,
       regions: regions
     },
     %{
       "configuration" => config,
       "environment" => scene.environment_provider.describe(scene.environment_config),
       "reference_ellipsoid" => Ellipsoid.describe(surface.shape),
       "numerical_guard_deg" => @guard_deg,
       "model" => "parallel_solar_cone_flat_mirror_geodesic_disk_enclosing_ball",
       "limits" => [
         "possible overlap is a conservative guard violation, not proof of actual illumination",
         "ideal flat mirror and declared angular padding; no aperture/deformation/scatter or irradiance threshold model",
         "finite solar disk used for full-occultation test; partial occultation retains the whole cone",
         "blocked/non-reflecting modes and back-face behavior are declared assumptions, not verified hardware behavior"
       ]
     }}
  end

  def prepare(_, _, _), do: {:error, :reflected_beam_requires_spherical_scene}

  @impl true
  def hold_verdict(%{scene: scene}, scene, mode) do
    case mode["parameters"]["optical_behavior"] do
      "blocked_by_assumption" -> :proved
      "reflecting" -> :scalar
      _ -> :unknown
    end
  end

  def hold_verdict(_, _, _), do: :scalar

  @impl true
  def fixed_mode_eligible?(params), do: params["optical_behavior"] == "blocked_by_assumption"

  @impl true
  def fixed_mode_proof(
        session,
        %{"parameters" => %{"optical_behavior" => "blocked_by_assumption"}} = mode,
        state,
        point
      ) do
    with {:ok, result} <- evaluate(state, point, mode, session),
         "supported" <- Orbital.MissionAnalysis.Path.Result.status(result) do
      %{"method" => "blocked_by_explicit_assumption"}
    else
      _ -> nil
    end
  end

  def fixed_mode_proof(_, _, _, _), do: nil

  @impl true
  def evaluate(state, pointing, mode, s) do
    unless Orbital.Foundation.Frame.compatible?(state.frame, pointing.frame),
      do: raise(ArgumentError, "path orientation frame must match state frame")

    case Map.get(mode["parameters"], "optical_behavior", "unknown") do
      behavior when behavior not in ["reflecting", "blocked_by_assumption"] ->
        {:ok,
         Result.build(
           [
             %CheckResult{
               id: "optical_mode",
               status: :unknown,
               details: %{"reason" => "mode_behavior_not_known"}
             }
           ],
           %{"mode" => mode}
         )}

      "blocked_by_assumption" ->
        {:ok,
         Result.build(
           [
             %CheckResult{
               id: "optical_mode",
               status: :supported,
               details: %{"reason" => "blocked_by_explicit_assumption"}
             }
           ],
           %{"mode" => mode}
         )}

      "reflecting" ->
        reflecting(state, pointing, mode, s)
    end
  end

  defp reflecting(state, pointing, mode, s) do
    with {:ok, e} <- SphericalScene.environment_at(s.scene, state) do
      r = SphericalScene.fixed(e, state.position_km)
      surface = s.surface
      scaled = SurfaceCap.scaled(surface, r)
      distance = V.norm(scaled)
      range = V.norm(r)
      nadir = V.scale(state.position_km, -1)

      limb =
        if range > surface.a,
          do: SphericalScene.degrees(:math.asin(surface.a / range)),
          else: 180.0

      sun_earth = angle(e.sun_direction, nadir)
      normal = Q.rotate(pointing.quaternion, s.normal)
      cosine = V.dot(normal, e.sun_direction)

      cond do
        distance <= surface.a ->
          {:error, :spacecraft_inside_reference_body}

        # Every ray intersecting the inscribed b-sphere hits the ellipsoid.
        # Only strict containment of the guarded solar disk proves full shadow.
        sun_earth + s.solar + @guard_deg < SphericalScene.degrees(:math.asin(surface.b / range)) ->
          empty("solar_disk_fully_occulted", mode)

        cosine <= :math.sin(SphericalScene.radians(s.solar + @guard_deg)) and s.back == "unknown" ->
          {:ok,
           Result.build(
             [
               %CheckResult{
                 id: "back_face",
                 status: :unknown,
                 details: %{"reason" => "back_face_optics_not_known"}
               }
             ],
             %{"mode" => mode}
           )}

        cosine <= -:math.sin(SphericalScene.radians(s.solar + @guard_deg)) and
            s.back == "non_reflecting_by_assumption" ->
          empty("non_reflecting_back_face_by_assumption", mode)

        true ->
          beam =
            Arguments.unit!(
              V.add(V.scale(e.sun_direction, -1), V.scale(normal, 2 * cosine)),
              "reflected ray"
            )

          fixed_beam = SphericalScene.fixed(e, beam)
          horizon = :math.acos(surface.a / distance)
          misses = angle(beam, nadir) > limb + s.cone + @guard_deg

          checks =
            case s.regions do
              [] ->
                [
                  %CheckResult{
                    id: "exclusion_regions",
                    status: :supported,
                    details: %{"reason" => "no_exclusion_regions_declared"}
                  }
                ]

              regions ->
                Enum.map(regions, fn region ->
                  region_check(r, fixed_beam, scaled, horizon, s.cone, misses, region)
                end)
            end

          location = if misses, do: :null, else: location(surface, scaled, fixed_beam)

          {:ok,
           Result.build(checks, %{
             "mode" => mode,
             "central_ray_hit" => location,
             "reflected_direction_inertial" => Tuple.to_list(beam),
             "cone_half_angle_deg" => s.cone,
             "cone_misses_body" => misses,
             "solar_disk_fully_visible" => sun_earth - s.solar > limb + @guard_deg
           })}
      end
    end
  end

  defp empty(reason, mode),
    do:
      {:ok,
       Result.build(
         [%CheckResult{id: "illumination", status: :supported, details: %{"reason" => reason}}],
         %{
           "mode" => mode,
           "central_ray_hit" => :null
         }
       )}

  defp location(surface, scaled, beam) do
    direction = Arguments.unit!(SurfaceCap.scaled(surface, beam), "scaled beam")

    case ray_hit(scaled, direction, surface.a) do
      nil ->
        :null

      {x, y, z} ->
        # The surface normal is parallel to T-transpose times the scaled hit.
        lat = :math.atan2(surface.k * z, :math.sqrt(x * x + y * y))

        %{
          "latitude_deg" => SphericalScene.degrees(lat),
          "longitude_deg" => wrap(SphericalScene.degrees(:math.atan2(y, x)))
        }
    end
  end

  defp region_check(r, beam, scaled, horizon, cone, misses, region) do
    {margin, reason} =
      cond do
        misses ->
          {:unknown, "cone_misses_body"}

        SurfaceCap.separation(scaled, region.axis) >
            horizon + region.angle + SphericalScene.radians(@guard_deg) ->
          {:unknown, "region_not_visible"}

        true ->
          to_center = V.subtract(region.point, r)
          distance = V.norm(to_center)

          bound =
            if distance <= region.ball,
              do: 180.0,
              else: SphericalScene.degrees(:math.asin(region.ball / distance))

          margin = angle(beam, to_center) - cone - bound - @guard_deg

          {margin,
           if(margin > 0,
             do: "cone_clear_of_region_bound",
             else: "possible_cone_overlap_with_region_bound"
           )}
      end

    %CheckResult{
      id: "region:#{region.id}",
      status: if(margin == :unknown or margin > 0, do: :supported, else: :violated),
      margin: margin,
      margin_unit: "deg",
      details: %{"reason" => reason}
    }
  end

  @doc "Near intersection of a unit ray from outside a sphere, or nil."
  def ray_hit(r, d, radius) do
    b = V.dot(r, d)
    c = V.dot(r, r) - radius * radius
    disc = b * b - c

    if b >= 0 or disc < 0 do
      nil
    else
      distance = c / (-b + :math.sqrt(max(0.0, disc)))
      V.add(r, V.scale(d, distance))
    end
  end

  defp angle(a, b), do: SphericalScene.degrees(SurfaceCap.separation(a, b))
  defp wrap(x), do: x - 360 * :math.floor((x + 180) / 360)
end
