defmodule Orbital.Imager.Models.Imaging do
  @moduledoc """
  Steerable optical imaging using the same scene and generic analysis runner.

  Predicts nominal small-angle footprint and center worst-axis ground sampling distance for
  a target-centered rectangular field of view. This is a geometric estimate; it does
  not model MTF, exposure, smear, cloud dynamics, terrain, or achieved attitude.
  """
  @behaviour Orbital.MissionAnalysis.Model
  alias Orbital.MissionAnalysis.Path.CheckResult
  alias Orbital.MissionAnalysis.Evaluation
  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionAnalysis.Support

  # Requests that differ only in id, value and resource costs search identically.
  @impl true
  def shared_search_key(request), do: Support.search_key(request)

  @impl true
  def discovery, do: Orbital.Imager.Discovery

  @impl true
  def pair_screen, do: Orbital.MissionAnalysis.SampledScreen

  @impl Orbital.MissionAnalysis.Model
  def id, do: "mission_analysis.model.imaging"

  @impl true
  def capabilities do
    %{
      "id" => "frame_imaging.v2",
      "validation_level" => "assumption_declared",
      "estimate" => "first_order_analytic",
      "outcomes" => ["nominal_center_worst_axis_gsd_m", "nominal_footprint_minor_km"],
      "pointing_model" => "target_centered_boresight",
      "tracking_model" => "sample_secant_rate"
    }
  end

  @hardware ~w(focal_length_m pixel_pitch_m columns rows bits_per_sample idle_power_w imaging_power_w)
  @optional ~w(maximum_gsd_m maximum_off_nadir_deg target_radius_km cloud_free_probability minimum_cloud_free_probability)

  @impl true
  def design_parameters,
    do: %{
      "max_off_nadir_deg" => "deg",
      "max_tracking_rate_deg_s" => "deg/s",
      "compression_ratio" => "1"
    }

  @impl true
  def operating_conditions, do: []

  @impl true
  def fidelity_declaration do
    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "frame_imaging.v2"},
      "component_kinds" => ["imaging_camera"],
      "binding_parameters" =>
        Map.new(Enum.zip(@hardware, ~w(m m {pixel} {pixel} bit W W)), fn {field, unit} ->
          {field,
           %{
             "unit" => unit,
             "property" => field,
             "required" => true,
             "description" => "Frame camera " <> String.replace(field, "_", " ")
           }}
        end),
      "not_represented" => [
        %{
          "id" => "image_quality",
          "properties" => ~w(mtf smear),
          "conditions" => [],
          "description" => "Geometric sampling only."
        }
      ],
      "out_of_scope" => [
        %{
          "id" => "mass",
          "properties" => ["mass"],
          "conditions" => [],
          "description" => "Mass belongs in the dry mass budget."
        }
      ]
    }
  end

  @impl true
  def payload!(payload) do
    payload = Map.put_new(payload, "compression_ratio", 1)

    Support.fields!(
      payload,
      @hardware ++ ~w(max_off_nadir_deg max_tracking_rate_deg_s compression_ratio),
      "camera payload"
    )

    for {key, limit} <- [{"columns", 1_000_000}, {"rows", 1_000_000}, {"bits_per_sample", 64}] do
      unless is_integer(payload[key]) and payload[key] in 1..limit,
        do: raise(ArgumentError, "invalid detector #{key}")
    end

    pitch = Support.number!(payload, "pixel_pitch_m", 1.0e-9, 0.01)
    scale = pitch / Support.number!(payload, "focal_length_m", 1.0e-6, 1.0e4)
    x = payload["columns"] * scale
    y = payload["rows"] * scale

    if max(x, y) > 2 * :math.tan(SphericalScene.radians(5)) + 1.0e-14,
      do: raise(ArgumentError, "camera field exceeds 10 degrees")

    idle = Support.number!(payload, "idle_power_w", 0, 1.0e9)
    power = Support.number!(payload, "imaging_power_w", idle, 1.0e9)

    %{
      scale: scale,
      width: x,
      minor: min(x, y),
      corner: SphericalScene.degrees(:math.atan(:math.sqrt(x * x + y * y) / 2)),
      volume:
        payload["columns"] * payload["rows"] * payload["bits_per_sample"] /
          Support.number!(payload, "compression_ratio", 1, 1.0e6),
      power: power,
      idle: idle,
      max_off_nadir: Support.number!(payload, "max_off_nadir_deg", 0, 89.9),
      max_rate: Support.positive!(payload, "max_tracking_rate_deg_s")
    }
  end

  @impl true
  def idle_parameters(payload),
    do: %{"power_load_w" => payload!(payload).idle, "data_rate_bit_s" => 0}

  @impl true
  def activity_parameters(request, payload) do
    camera = payload!(payload)

    duration =
      if request.segment, do: request.segment.request.duration_s, else: request.duration_s

    %{
      "power_load_w" => camera.power - camera.idle,
      "data_rate_bit_s" => camera.volume / duration,
      "imaging_behavior" => "enabled"
    }
  end

  def expected_value(priority, probability) do
    Orbital.Foundation.Arguments.number!(priority, "priority", 0, 1.0e15) *
      Orbital.Foundation.Arguments.number!(probability, "cloud-free probability", 0, 1)
  end

  @impl true
  def prepare(request, payload, %SphericalScene{} = scene) do
    geometry = Support.context!(request, scene)
    camera = payload!(payload)
    shape = Orbital.Foundation.CentralBody.surface(scene.body)
    p = request.parameters

    Support.fields!(
      p,
      ~w(minimum_elevation_deg minimum_target_sun_elevation_deg) ++
        Map.keys(Map.take(p, @optional)),
      "imaging parameters"
    )

    cloud =
      if Map.has_key?(p, "cloud_free_probability"),
        do: Support.number!(p, "cloud_free_probability", 0, 1)

    if is_nil(cloud) and Map.has_key?(p, "minimum_cloud_free_probability"),
      do: raise(ArgumentError, "missing cloud-free probability")

    session =
      Map.merge(camera, %{
        scene: scene,
        polar_radius_km: shape.a_km * (1 - shape.f),
        target: request.subject,
        prepared_site: SphericalScene.site_constants(scene, request.subject),
        min_elevation:
          max(
            request.subject.minimum_elevation_deg,
            Support.number!(p, "minimum_elevation_deg", 0, 89.9)
          ),
        min_sun_elevation: Support.number!(p, "minimum_target_sun_elevation_deg", -90, 90),
        max_off_nadir:
          min(
            camera.max_off_nadir,
            Support.number!(
              Map.put_new(p, "maximum_off_nadir_deg", 89.9),
              "maximum_off_nadir_deg",
              0,
              89.9
            )
          ),
        max_gsd: if(Map.has_key?(p, "maximum_gsd_m"), do: Support.positive!(p, "maximum_gsd_m")),
        cloud: cloud,
        min_cloud:
          if(Map.has_key?(p, "minimum_cloud_free_probability"),
            do: Support.number!(p, "minimum_cloud_free_probability", 0, 1)
          ),
        target_radius:
          Support.number!(Map.put_new(p, "target_radius_km", 0), "target_radius_km", 0, 1.0e6)
      })

    {:ok, session,
     %{
       "geometry" => geometry,
       "payload" => payload,
       "image_volume_bit" => camera.volume,
       "imaging_power_w" => camera.power,
       "requirements" => p,
       "known_limits" => [
         "nominal small-angle target-centered field of view; full FOV <= 10 degrees",
         "GSD is a center differential estimate, not a fieldwide worst-pixel bound",
         "no optical MTF, exposure, smear, or atmospheric model",
         "no pointing error or achieved attitude",
         "tracking is a sampled secant, not an instantaneous bound"
       ]
     }}
  end

  def prepare(_request, _payload, _context), do: {:error, :imaging_requires_spherical_scene}

  @impl true
  def evaluate(state, previous, session) do
    with {:ok, scene} <- SphericalScene.at_prepared(session.scene, state, session.prepared_site),
         do: evaluate_scene(state, previous, session, scene)
  end

  defp evaluate_scene(state, previous, session, scene) do
    with {:ok, rate} <- Support.rate(scene, state, previous, session, & &1.target_direction) do
      cosine = max(0.0, :math.sin(SphericalScene.radians(scene.elevation_deg)))

      width_m = scene.slant_range_km * 1000 * session.minor
      pixel = scene.slant_range_km * 1000 * session.scale
      gsd = if cosine > 1.0e-9, do: pixel / cosine
      # The polar-radius sphere is contained in the reference ellipsoid.
      # Bound the whole detector at any roll by its circumscribed cone.
      radius = Orbital.Foundation.Vector3.norm(state.position_km)
      limb = SphericalScene.degrees(:math.asin(min(1.0, session.polar_radius_km / radius)))
      clearance = limb - scene.off_nadir_deg

      checks =
        [
          Support.check(
            "frame_inside_inscribed_limb",
            clearance > session.corner,
            clearance,
            session.corner,
            :strict_min,
            "deg"
          ),
          Support.check(
            "minimum_elevation_deg",
            scene.elevation_deg >= session.min_elevation,
            scene.elevation_deg,
            session.min_elevation,
            :min,
            "deg"
          ),
          Support.check(
            "minimum_target_sun_elevation_deg",
            scene.target_sun_elevation_deg >= session.min_sun_elevation,
            scene.target_sun_elevation_deg,
            session.min_sun_elevation,
            :min,
            "deg"
          ),
          Support.check(
            "maximum_off_nadir_deg",
            scene.off_nadir_deg <= session.max_off_nadir,
            scene.off_nadir_deg,
            session.max_off_nadir,
            :max,
            "deg"
          ),
          Support.check("tracking_rate_known", rate != nil, rate != nil, true),
          Support.check(
            "maximum_tracking_rate_deg_s",
            rate != nil and rate <= session.max_rate,
            rate,
            session.max_rate,
            :max,
            "deg/s"
          ),
          Support.check(
            "target_contained_in_nominal_footprint",
            cosine > 0 and 2 * session.target_radius <= width_m / 1000,
            if(cosine > 0, do: 2 * session.target_radius, else: nil),
            width_m / 1000,
            :max,
            "km"
          )
        ] ++
          if(session.max_gsd,
            do: [
              Support.check(
                "maximum_nominal_center_gsd_m",
                gsd != nil and gsd <= session.max_gsd,
                gsd,
                session.max_gsd,
                :max,
                "m"
              )
            ],
            else: []
          ) ++
          if(session.min_cloud,
            do: [
              Support.check(
                "minimum_cloud_free_probability",
                session.cloud >= session.min_cloud,
                session.cloud,
                session.min_cloud,
                :min,
                "1"
              )
            ],
            else: []
          )

      {:ok,
       Evaluation.new!(
         checks,
         Map.merge(SphericalScene.metrics(scene), %{
           "required_tracking_rate_deg_s" => rate,
           "nominal_center_worst_axis_gsd_m" => gsd,
           "nominal_footprint_minor_km" => width_m / 1000,
           "nominal_swath_km" => session.width * scene.slant_range_km,
           "nominal_center_cross_range_gsd_m" => pixel,
           "image_volume_bit" => session.volume,
           "imaging_power_w" => session.power
         })
       )}
    end
  end

  @impl true
  def opportunity_functions(session, source, lookback) do
    specs =
      [
        {"frame_inside_inscribed_limb", "deg", 1.0e-9, true},
        {"minimum_elevation_deg", "deg", 1.0e-9},
        {"minimum_target_sun_elevation_deg", "deg", 1.0e-9},
        {"maximum_off_nadir_deg", "deg", 1.0e-9},
        {"tracking_rate_known", "1", 0},
        {"maximum_tracking_rate_deg_s", "deg/s", 1.0e-9},
        {"target_contained_in_nominal_footprint", "km", 1.0e-9}
      ] ++
        if(session.max_gsd, do: [{"maximum_nominal_center_gsd_m", "m", 1.0e-9}], else: []) ++
        if(session.min_cloud, do: [{"minimum_cloud_free_probability", "1", 0}], else: [])

    {:ok,
     Orbital.MissionAnalysis.Opportunity.Functions.from_evaluation(
       __MODULE__,
       session,
       source,
       lookback,
       specs
     )}
  end

  @impl true
  def evaluate_attitude(state, prior, session, point) do
    with {:ok, scene} <- SphericalScene.at_prepared(session.scene, state, session.prepared_site),
         {:ok, row} <- evaluate_scene(state, prior, session, scene) do
      axis = Orbital.Attitude.Alignment.boresight(point["body_to_payload_quaternion"])
      target = scene.target_direction

      error =
        if target,
          do: Orbital.Attitude.Alignment.error_deg(point["quaternion_wxyz"], axis, target),
          else: 180.0

      check = %{
        "id" => "achieved_axis_consistency",
        "passed" => error <= 1.0e-7,
        "error_deg" => error
      }

      {:ok, %{row | checks: [check | row.checks]}}
    end
  end

  @impl true
  def pointing_law(session, config) do
    Orbital.Attitude.Law.mounted(:site, config, session.scene)
  end

  @impl true
  def activity_mode(mode, _session) do
    behavior = Map.get(mode["parameters"], "imaging_behavior", "unknown")

    status =
      case behavior do
        "enabled" -> :supported
        "disabled_by_assumption" -> :violated
        _ -> :unknown
      end

    {:ok,
     Orbital.MissionAnalysis.Path.Result.build(
       [
         %CheckResult{
           id: "service_operating_mode",
           status: status,
           details: %{"reason" => "declared_imaging_behavior:#{inspect(behavior)}"}
         }
       ],
       %{"mode" => mode}
     )}
  end
end
