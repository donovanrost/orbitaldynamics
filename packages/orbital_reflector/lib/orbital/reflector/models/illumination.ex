defmodule Orbital.Reflector.Models.Illumination do
  @moduledoc """
  First-order flat-mirror illumination of a centered circular surface region.

  Normal bisects spacecraft-to-Sun and spacecraft-to-target unit vectors. Power
  is incident irradiance times projected mirror area, reflectivity, and declared
  atmospheric transmission. The finite solar disk gives a nominal beam diameter
  `2 range tan(solar_angular_diameter/2)`; its planar ground projection is an
  ellipse. Irradiance is nominal uniform-disk ground irradiance, not a measured
  lower bound. Finite aperture edges, limb darkening, flexible optics, clouds,
  pointing errors, penumbra, and achieved attitude are unmodeled.
  """
  @behaviour Orbital.MissionAnalysis.Model
  alias Orbital.MissionAnalysis.Path.CheckResult
  alias Orbital.Foundation.Vector3
  alias Orbital.MissionAnalysis.Opportunity.Functions
  alias Orbital.MissionAnalysis.Evaluation
  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionAnalysis.Support

  @impl Orbital.MissionAnalysis.Model
  def id, do: "mission_analysis.model.illumination"

  @doc "Binding inputs and limits of this model for component fidelity reports."
  def fidelity_declaration,
    do: %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "flat_mirror_illumination.v1"},
      "component_kinds" => ["flat_mirror"],
      "binding_parameters" => %{
        "mirror_area_m2" => %{
          "unit" => "m2",
          "required" => true,
          "property" => "mirror_area_m2",
          "description" => "Reflecting surface area."
        },
        "mirror_max_dimension_m" => %{
          "unit" => "m",
          "required" => true,
          "property" => "mirror_max_dimension_m",
          "description" => "Maximum mirror dimension used for the geometric validity check."
        },
        "reflectivity" => %{
          "unit" => "1",
          "required" => true,
          "property" => "reflectivity",
          "description" => "Scalar reflected fraction."
        }
      },
      "not_represented" => [
        %{
          "id" => "surface",
          "description" => "Ideal flat specular reflection omits surface figure and scatter.",
          "properties" => ["surface_figure", "specularity"],
          "conditions" => []
        },
        %{
          "id" => "reflectance",
          "description" => "Reflectivity is independent of wavelength and incidence angle.",
          "properties" => ["spectral_reflectivity", "angular_reflectivity"],
          "conditions" => ["wavelength", "incidence_angle"]
        },
        %{
          "id" => "degradation",
          "description" => "Reflectivity is constant over time.",
          "properties" => ["degradation_rate"],
          "conditions" => []
        },
        %{
          "id" => "diffraction",
          "description" => "The geometric footprint omits aperture diffraction.",
          "properties" => ["diffraction"],
          "conditions" => []
        }
      ],
      "out_of_scope" => [
        %{
          "id" => "mass",
          "description" => "Part mass does not enter this model.",
          "properties" => ["mass"],
          "conditions" => []
        }
      ]
    }

  @payload_fields ~w(mirror_area_m2 mirror_max_dimension_m reflectivity atmospheric_transmission
    solar_irradiance_w_m2 solar_angular_diameter_deg max_mirror_incidence_deg max_tracking_rate_deg_s)
  @request_fields ~w(minimum_elevation_deg maximum_target_sun_elevation_deg minimum_irradiance_w_m2 target_radius_km)

  # Requests that differ only in id, value and resource costs search identically.
  @impl true
  def shared_search_key(request), do: Support.search_key(request)

  @impl true
  def pair_screen, do: Orbital.MissionAnalysis.SampledScreen

  @impl true
  def capabilities do
    %{
      "id" => "flat_mirror_illumination.v1",
      "validation_level" => "unvalidated_analytic_estimate",
      "outcomes" => [
        "nominal_irradiance_w_m2",
        "nominal_footprint_minor_km",
        "nominal_footprint_major_km"
      ],
      "pointing_model" => "ideal_specular_normal",
      "tracking_model" => "sample_secant_rate"
    }
  end

  @doc "Validate a mirror configuration and return its numerical model inputs."
  def payload!(payload) do
    Support.fields!(payload, @payload_fields, "mirror payload")
    area = Support.positive!(payload, "mirror_area_m2")
    dimension = Support.positive!(payload, "mirror_max_dimension_m")

    if area > dimension * dimension,
      do: raise(ArgumentError, "mirror area exceeds bounding square")

    %{
      area: area,
      dimension: dimension,
      reflectivity: Support.number!(payload, "reflectivity", 0, 1),
      transmission: Support.number!(payload, "atmospheric_transmission", 0, 1),
      solar_flux: Support.positive!(payload, "solar_irradiance_w_m2"),
      solar_angle: Support.number!(payload, "solar_angular_diameter_deg", 0.001, 10),
      max_incidence: Support.number!(payload, "max_mirror_incidence_deg", 0, 89.9),
      max_rate: Support.positive!(payload, "max_tracking_rate_deg_s")
    }
  end

  @impl true
  def prepare(request, payload, %SphericalScene{} = scene) do
    geometry = Support.context!(request, scene)
    optics = payload!(payload)
    Support.fields!(request.parameters, @request_fields, "illumination parameters")
    p = request.parameters

    values =
      Map.merge(optics, %{
        min_elevation:
          max(
            request.subject.minimum_elevation_deg,
            Support.number!(p, "minimum_elevation_deg", 0, 89.9)
          ),
        max_sun_elevation: Support.number!(p, "maximum_target_sun_elevation_deg", -90, 90),
        min_irradiance: Support.positive!(p, "minimum_irradiance_w_m2"),
        target_radius: Support.number!(p, "target_radius_km", 0, 1.0e6),
        scene: scene,
        prepared_site: SphericalScene.site_constants(scene, request.subject),
        target: request.subject
      })

    {:ok, values,
     %{
       "geometry" => geometry,
       "payload" => payload,
       "requirements" => p,
       "optics" => "uniform_solar_disk_small_flat_mirror_planar_ground_projection",
       "small_mirror_limit" => "max mirror dimension <= 5% of nominal solar-image diameter",
       "known_limits" => [
         "no focusing or optical deformation",
         "no limb darkening or finite aperture edge convolution",
         "constant declared atmospheric transmission; no cloud prediction",
         "no pointing error or attitude dynamics",
         "tracking is a sampled secant, not a bound on instantaneous rate",
         "no initial acquisition or settling model"
       ]
     }}
  end

  def prepare(_request, _payload, _context), do: {:error, :illumination_requires_spherical_scene}

  @impl true
  def evaluate(state, previous, session) do
    with {:ok, row} <- evaluate_raw(state, previous, session) do
      {:ok, Evaluation.new!(row.checks, row.metrics)}
    end
  end

  @impl true
  def evaluate_raw(state, previous, session) do
    with {:ok, row} <- numerical_row(state, previous, session), do: {:ok, full_row(row)}
  end

  defp numerical_row(state, previous, session) do
    with {:ok, {scene, n, optics, _}} <- scalar_state(state, session),
         {:ok, prior_normal} <- prior_normal(previous, session) do
      rate =
        if previous && n,
          do:
            SphericalScene.tracking_rate(
              prior_normal,
              n,
              state.epoch.seconds_since_j2000,
              previous.epoch.seconds_since_j2000
            )

      {:ok, finish_row(scene, n, rate, session, optics)}
    end
  end

  defp prior_normal(nil, _), do: {:ok, nil}

  defp prior_normal(state, session) do
    SphericalScene.at_site(session.scene, state, session.prepared_site, fn scene, env ->
      if n = normal(scene), do: SphericalScene.inertial(env, n)
    end)
  end

  defp scalar_state(state, session) do
    SphericalScene.at_site(session.scene, state, session.prepared_site, fn scene, env ->
      n = normal(scene)
      optics = optics(scene, n, session)
      direction = SphericalScene.inertial(env, scene.target_direction)

      {%{scene | target_direction: direction, sun_direction: env.sun_direction},
       n && SphericalScene.inertial(env, n), optics, nil}
    end)
  end

  @impl true
  def evaluate_batch(pairs, session) when length(pairs) <= 32 do
    with {:ok, rows} <- numerical_batch(pairs, session), do: {:ok, Enum.map(rows, &full_row/1)}
  end

  defp numerical_batch(pairs, session) do
    states =
      pairs
      |> Enum.flat_map(fn {state, prior} -> if prior, do: [state, prior], else: [state] end)
      |> Enum.uniq()

    with {:ok, indexed} <- batch_states(states, session) do
      {:ok,
       Enum.map(pairs, fn {state, prior} ->
         {scene, n, optics, margins} = Map.fetch!(indexed, state)

         rate =
           if prior && n do
             {_, before, _, _} = Map.fetch!(indexed, prior)

             SphericalScene.tracking_rate(
               before,
               n,
               state.epoch.seconds_since_j2000,
               prior.epoch.seconds_since_j2000
             )
           end

         row = finish_row(scene, n, rate, session, optics)
         if margins, do: Map.put(row, "native_margins", margins), else: row
       end)}
    end
  end

  defp batch_states(states, session) do
    if __MODULE__.Native.available() do
      __MODULE__.Native.states(states, session)
    else
      Enum.reduce_while(states, {:ok, %{}}, fn state, {:ok, acc} ->
        case scalar_state(state, session) do
          {:ok, sample} -> {:cont, {:ok, Map.put(acc, state, sample)}}
          error -> {:halt, error}
        end
      end)
    end
  end

  defp optics(scene, n, session) do
    cosine = if n, do: max(0, Vector3.dot(n, scene.sun_direction)), else: 0.0
    incidence = SphericalScene.degrees(:math.acos(SphericalScene.clamp(cosine)))
    ground_cosine = max(0.0, :math.sin(SphericalScene.radians(scene.elevation_deg)))

    diameter_m =
      2 * scene.slant_range_km * 1000 *
        :math.tan(SphericalScene.radians(session.solar_angle) / 2)

    beam_area_m2 = :math.pi() * :math.pow(diameter_m / 2, 2)

    power_w =
      session.solar_flux * session.area * cosine * session.reflectivity * session.transmission

    # Report physically available power only while the ideal point-Sun is visible.
    power_w = if scene.spacecraft_sunlit?, do: power_w, else: 0.0
    irradiance = power_w * ground_cosine / beam_area_m2

    {incidence, ground_cosine, diameter_m, power_w, irradiance}
  end

  defp finish_row(
         scene,
         n,
         rate,
         session,
         {incidence, ground_cosine, diameter_m, power_w, irradiance}
       ) do
    minor_km = diameter_m / 1000
    major_km = if ground_cosine > 1.0e-9, do: minor_km / ground_cosine, else: nil

    values = [
      [
        scene.elevation_deg > session.solar_angle / 2,
        scene.elevation_deg,
        session.solar_angle / 2
      ],
      [scene.elevation_deg >= session.min_elevation, scene.elevation_deg, session.min_elevation],
      [
        scene.target_sun_elevation_deg <= session.max_sun_elevation,
        scene.target_sun_elevation_deg,
        session.max_sun_elevation
      ],
      [scene.spacecraft_sunlit?, scene.spacecraft_sunlit?, true],
      [n != nil, n != nil, true],
      [incidence <= session.max_incidence, incidence, session.max_incidence],
      [rate != nil, rate != nil, true],
      [rate != nil and rate <= session.max_rate, rate, session.max_rate],
      [session.dimension <= 0.05 * diameter_m, session.dimension / diameter_m, 0.05],
      [
        ground_cosine > 0 and 2 * session.target_radius <= minor_km,
        if(ground_cosine > 0, do: 2 * session.target_radius, else: nil),
        minor_km
      ],
      [irradiance >= session.min_irradiance, irradiance, session.min_irradiance]
    ]

    # The named checks already hold elevation, Sun angle, incidence, tracking,
    # irradiance and minor diameter. Keep only independent evidence fields on
    # the scan grid. Expand their names when a caller actually retains a row.
    extra = [
      scene.slant_range_km,
      scene.off_nadir_deg,
      Tuple.to_list(scene.target_direction),
      if(n, do: Tuple.to_list(n)),
      power_w,
      major_km
    ]

    %{"values" => values, "extra" => extra, "feasible" => Enum.all?(values, &hd/1)}
  end

  @layout [
    {"solar_image_above_tangent_horizon", :strict_min, "deg"},
    {"minimum_elevation_deg", :min, "deg"},
    {"maximum_target_sun_elevation_deg", :max, "deg"},
    {"spacecraft_sunlit", nil, nil},
    {"specular_geometry", nil, nil},
    {"maximum_mirror_incidence_deg", :max, "deg"},
    {"tracking_rate_known", nil, nil},
    {"maximum_tracking_rate_deg_s", :max, "deg/s"},
    {"small_mirror_approximation", :max, "ratio"},
    {"target_contained_in_nominal_footprint", :max, "km"},
    {"minimum_nominal_irradiance_w_m2", :min, "W/m2"}
  ]

  defp full_row(row) do
    checks = Enum.zip_with(@layout, row["values"], &check/2)
    [range, off_nadir, direction, normal, power, major] = row["extra"]

    [
      [_, elevation, _],
      _,
      [_, sun, _],
      [lit, _, _],
      _,
      [_, incidence, _],
      _,
      [_, rate, _],
      _,
      [_, _, minor],
      [_, irradiance, _]
    ] = row["values"]

    metrics = %{
      "slant_range_km" => range,
      "off_nadir_deg" => off_nadir,
      "target_direction" => direction,
      "mirror_normal" => normal,
      "reflected_transmitted_power_w" => power,
      "nominal_footprint_major_km" => major,
      "elevation_deg" => elevation,
      "target_sun_elevation_deg" => sun,
      "spacecraft_sunlit" => lit,
      "mirror_incidence_deg" => incidence,
      "required_tracking_rate_deg_s" => rate,
      "nominal_footprint_minor_km" => minor,
      "nominal_irradiance_w_m2" => irradiance
    }

    %Evaluation{checks: checks, metrics: metrics}
  end

  defp check({id, nil, nil}, [passed, actual, limit]),
    do: Support.check(id, passed, actual, limit)

  defp check({id, sense, unit}, [passed, actual, limit]),
    do: Support.check(id, passed, actual, limit, sense, unit)

  for {descriptor, index} <- Enum.with_index(@layout) do
    defp lookup(sample, unquote(elem(descriptor, 0))) do
      check = check(unquote(Macro.escape(descriptor)), Enum.at(sample["values"], unquote(index)))

      if Map.has_key?(check, "margin") and is_nil(check["margin"]),
        do: %{check | "margin" => :null},
        else: check
    end
  end

  defp failed_ids(%{"feasible" => true}), do: []

  defp failed_ids(row) do
    for {{id, _, _}, [false, _, _]} <- Enum.zip(@layout, row["values"]), do: id
  end

  defp decode(row) do
    raw = full_row(row)
    validated = Evaluation.new!(raw.checks, raw.metrics)
    %{"checks" => validated.checks, "metrics" => validated.metrics, "feasible" => row["feasible"]}
  end

  @impl true
  def opportunity_functions(session, source, lookback) do
    {specs, overrides} = constraints(session)
    {:ok, Functions.from_evaluation(__MODULE__, session, source, lookback, specs, overrides)}
  end

  @impl true
  def compact_opportunity(session, source, lookback, batch?) do
    evaluation =
      Functions.observation_function(
        session,
        source,
        lookback,
        &numerical_row/3,
        if(batch?, do: &numerical_batch/2),
        fn row -> {:ok, 1, nil, row} end
      )

    {specs, overrides} = constraints(session)
    functions = Functions.from_observation(evaluation, lookback, specs, overrides, &lookup/2)
    {:ok, evaluation, functions, &lookup/2, &decode/1, &failed_ids/1}
  end

  defp constraints(session) do
    specs = [
      {"solar_image_above_tangent_horizon", "deg", 1.0e-9, true},
      {"minimum_elevation_deg", "deg", 1.0e-9},
      {"maximum_target_sun_elevation_deg", "deg", 1.0e-9},
      {"spacecraft_sunlit", "km", 1.0e-8},
      {"specular_geometry", "1", 1.0e-14},
      {"maximum_mirror_incidence_deg", "deg", 1.0e-9},
      {"tracking_rate_known", "1", 0},
      {"maximum_tracking_rate_deg_s", "deg/s", 1.0e-9},
      {"small_mirror_approximation", "ratio", 1.0e-12},
      {"target_contained_in_nominal_footprint", "km", 1.0e-9},
      {"minimum_nominal_irradiance_w_m2", "W/m2", 1.0e-12}
    ]

    signed = fn name ->
      fn _, sample, check ->
        {:ok, get_in(sample, ["native_margins", name]) || check["margin"], nil, %{}}
      end
    end

    overrides = %{
      "solar_image_above_tangent_horizon" => signed.("limb"),
      "minimum_elevation_deg" => signed.("elevation"),
      "spacecraft_sunlit" => fn
        _, %{"native_margins" => %{"shadow" => margin}}, _ ->
          {:ok, margin, nil, %{"model" => "point_sun_cylindrical_shadow_margin"}}

        state, _, _ ->
          with {:ok, environment} <- SphericalScene.environment_at(session.scene, state) do
            axial = Vector3.dot(state.position_km, environment.sun_direction)

            perpendicular =
              Vector3.norm(
                Vector3.subtract(
                  state.position_km,
                  Vector3.scale(environment.sun_direction, axial)
                )
              )

            {:ok, max(axial, perpendicular - session.scene.body.equatorial_radius_km), nil,
             %{"model" => "point_sun_cylindrical_shadow_margin"}}
          end
      end,
      "specular_geometry" => fn
        _, %{"native_margins" => %{"specular" => margin}}, _ ->
          {:ok, margin, nil, %{}}

        state, _, _ ->
          with {:ok, g} <- SphericalScene.at_prepared(session.scene, state, session.prepared_site) do
            {:ok, Vector3.norm(Vector3.add(g.sun_direction, g.target_direction)) - 1.0e-12, nil,
             %{}}
          end
      end,
      "minimum_nominal_irradiance_w_m2" => fn _, sample, check ->
        # The existing service model switches power off in shadow. Treat that
        # branch as outside this scalar's known domain; the separate continuous
        # sunlight constraint handles its boundary without inventing a zero of
        # a discontinuous irradiance margin.
        if sunlit?(sample),
          do:
            {:ok, get_in(sample, ["native_margins", "irradiance"]) || check["margin"], nil, %{}},
          else: {:unknown, :irradiance_shadow_branch}
      end
    }

    {specs, overrides}
  end

  defp sunlit?(%{"values" => [_, _, _, [lit, _, _] | _]}), do: lit
  defp sunlit?(%{"metrics" => metrics}), do: metrics["spacecraft_sunlit"]

  def normal(scene) do
    vector = Vector3.add(scene.sun_direction, scene.target_direction)
    norm = Vector3.norm(vector)
    if norm < 1.0e-12, do: nil, else: Vector3.scale(vector, 1.0 / norm)
  end

  @impl true
  def pointing(state, session, configuration) do
    with {:ok, direction} <- prior_normal(state, session) do
      if direction == nil,
        do: {:unknown, :pointing_direction_undefined},
        else:
          Orbital.Foundation.Pointing.from_direction(
            direction,
            state.frame,
            configuration
          )
    end
  end

  @impl true
  def activity_mode(mode, _session) do
    behavior = Map.get(mode["parameters"], "optical_behavior", "unknown")

    status =
      case behavior do
        "reflecting" -> :supported
        "blocked_by_assumption" -> :violated
        _ -> :unknown
      end

    {:ok,
     Orbital.MissionAnalysis.Path.Result.build(
       [
         %CheckResult{
           id: "service_operating_mode",
           status: status,
           details: %{"reason" => "declared_optical_behavior:#{inspect(behavior)}"}
         }
       ],
       %{"mode" => mode}
     )}
  end
end
