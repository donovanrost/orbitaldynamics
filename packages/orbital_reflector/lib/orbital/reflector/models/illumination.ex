defmodule Orbital.Reflector.Models.Illumination do
  @moduledoc """
  First-order flat-mirror illumination of a centered circular surface region.

  Normal bisects spacecraft-to-Sun and spacecraft-to-target unit vectors. Power
  is incident irradiance times projected mirror area, reflectivity, and declared
  atmospheric transmission. The finite solar disk gives a nominal beam diameter
  `2 range tan(solar_angular_diameter/2)`; its planar ground projection is an
  ellipse. Irradiance is nominal uniform-disk ground irradiance, not a measured
  lower bound. Finite aperture edges, limb darkening, flexible optics, clouds,
  random pointing errors, penumbra, and achieved attitude are unmodeled.
  """
  @behaviour Orbital.MissionAnalysis.Model
  alias Orbital.MissionAnalysis.Path.CheckResult
  alias Orbital.Foundation.Vector3
  alias Orbital.MissionAnalysis.Opportunity.Functions
  alias Orbital.MissionAnalysis.Evaluation
  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionAnalysis.Support
  alias __MODULE__.{Indexed, Native}

  @doc "Limitations of the analytical irradiance estimate."
  def validation_limits do
    [
      "Nominal uniform-disk irradiance is an analytic estimate, not a measured lower bound.",
      "Excludes diffraction, limb darkening, penumbra, clouds, flexible optics, random pointing error and achieved attitude.",
      "Internal analytical comparison only. No external validation or flight-fidelity claim."
    ]
  end

  @impl Orbital.MissionAnalysis.Model
  def id, do: "mission_analysis.model.illumination"

  @impl true
  def design_parameters,
    do: %{"max_mirror_incidence_deg" => "deg", "max_tracking_rate_deg_s" => "deg/s"}

  @impl true
  def operating_conditions,
    do: ~w(atmospheric_transmission solar_irradiance_w_m2 solar_angular_diameter_deg)

  @doc "Binding inputs and limits of this model for component fidelity reports."
  @impl true
  def fidelity_declaration,
    do: %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "flat_mirror_illumination.v1"},
      "validation_record" => id() <> ".flat_mirror_illumination.v1",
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
          "id" => "thermal",
          "description" =>
            "Heat storage and temperature limits belong to a separate thermal resource.",
          "properties" =>
            ~w(heat_capacity_j_k operating_min_k operating_max_k survival_min_k survival_max_k),
          "conditions" => []
        },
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
  @request_fields ~w(minimum_elevation_deg maximum_target_sun_elevation_deg site_service)

  # Requests that differ only in id, value and resource costs search identically.
  @impl true
  def shared_search_key(request), do: Support.search_key(request)

  @impl true
  def discovery, do: Orbital.Reflector.Models.Illumination.Discovery

  @impl true
  def pair_screen, do: Orbital.MissionAnalysis.SampledScreen

  @impl true
  def capabilities do
    %{
      "id" => "flat_mirror_illumination.v1",
      "validation_level" => "analysis",
      "validation_record" => id() <> ".flat_mirror_illumination.v1",
      "estimate" => "first_order_analytic",
      "known_limits" => validation_limits(),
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
  @impl true
  def payload!(payload) do
    Support.fields!(
      Map.drop(payload, ~w(beam_pointing_bias_deg beam_pointing_bias_axis)),
      @payload_fields,
      "mirror payload"
    )

    axis = Map.get(payload, "beam_pointing_bias_axis", "along_ground_azimuth")

    unless axis in ~w(along_ground_azimuth across_ground_azimuth),
      do: raise(ArgumentError, "invalid beam bias axis")

    bias =
      Support.number!(
        Map.put_new(payload, "beam_pointing_bias_deg", 0.0),
        "beam_pointing_bias_deg",
        0,
        89.9
      )

    area = Support.positive!(payload, "mirror_area_m2")
    dimension = Support.positive!(payload, "mirror_max_dimension_m")

    if area > dimension * dimension,
      do: raise(ArgumentError, "mirror area exceeds bounding square")

    %{
      bias_slope:
        :math.tan(SphericalScene.radians(bias)) *
          if(axis == "along_ground_azimuth", do: 1, else: -1),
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
  def site_service(request) do
    case request.parameters["site_service"] do
      %{
        "region" => %{"kind" => "disk", "radius_km" => r} = region,
        "target" => %{"statistic" => "region_mean", "unit" => "W/m2", "value" => x} = target
      } = service
      when (map_size(service) == 2 or
              (map_size(service) == 3 and is_map(:erlang.map_get("coverage", service)))) and
             map_size(region) == 2 and map_size(target) == 3 and
             is_number(r) and r > 0 and r <= 1.0e6 and is_number(x) and x > 0 ->
        service

      _ ->
        raise ArgumentError, "expected a disk and positive region_mean site target in W/m2"
    end
  end

  @impl true
  def contributions(states, %{backend: {:native, 9}} = session) do
    work = Enum.with_index(states, fn _, i -> {i, 0, nil} end)
    rows = Indexed.evaluate(states, [session], work)

    data =
      for {:ok,
           <<range::float, _::binary-size(96), ground::float, _::float, power::float,
             _::binary-size(24), value::float>>, _, _, _, _} <- rows,
          do: {value, [range, ground, power]}

    if length(data) == length(states), do: {:ok, data}, else: {:error, :invalid_beam_geometry}
  end

  def contributions(states, session) do
    pairs = Enum.map(states, &{&1, nil})

    with {:ok, rows} <- numerical_batch(pairs, session) do
      {:ok,
       Enum.map(rows, fn row ->
         [range, _, _, _, power, _, _, _, ground, value] = row["extra"]
         {value, [range, ground, power]}
       end)}
    end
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
        target_radius: site_service(request)["region"]["radius_km"],
        scene: scene,
        backend: Native.point_backend(),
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
         "fixed reflected-axis bias affects photometry only",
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

  defp numerical_row(state, prior, %{backend: {:native, 9}} = session) do
    native_row(Indexed.one(state, prior, session), session)
  end

  defp numerical_row(state, prior, session) do
    with {:ok, current} <- elixir_state(state, session),
         {:ok, previous} <- if(prior, do: elixir_state(prior, session), else: {:ok, nil}) do
      reference_row(current, previous, session)
    end
  end

  defp elixir_state(state, session) do
    with {:ok, env} <- SphericalScene.environment_at(session.scene, state, :position) do
      fixed_geometry(
        SphericalScene.fixed(env, state.position_km),
        SphericalScene.fixed(env, env.sun_direction),
        Orbital.Foundation.Epoch.to_seconds(state.epoch),
        env,
        session
      )
    end
  end

  @impl true
  def evaluate_batch(pairs, session) when length(pairs) <= 32 do
    with {:ok, rows} <- numerical_batch(pairs, session), do: {:ok, Enum.map(rows, &full_row/1)}
  end

  defp numerical_batch(pairs, %{backend: {:native, 9}} = session) do
    results = Enum.map(native_pairs(pairs, session), &native_row(&1, session))

    case Enum.find(results, &match?({:error, _}, &1)) do
      nil -> {:ok, Enum.map(results, &elem(&1, 1))}
      error -> error
    end
  end

  defp numerical_batch(pairs, session) do
    states =
      pairs
      |> Enum.flat_map(fn {state, prior} -> if prior, do: [state, prior], else: [state] end)
      |> Enum.uniq()

    samples = Map.new(states, &{&1, elixir_state(&1, session)})

    Enum.reduce_while(pairs, {:ok, []}, fn {s, p}, {:ok, rows} ->
      result =
        with {:ok, cur} <- Map.fetch!(samples, s),
             {:ok, prev} <- if(p, do: Map.fetch!(samples, p), else: {:ok, nil}) do
          reference_row(cur, prev, session)
        end

      case result do
        {:ok, row} -> {:cont, {:ok, [row | rows]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      error -> error
    end
  end

  defp native_pairs(pairs, session) do
    states = pairs |> Enum.flat_map(fn {s, p} -> if p, do: [s, p], else: [s] end) |> Enum.uniq()
    index = states |> Enum.with_index() |> Map.new()
    work = for {s, p} <- pairs, do: {Map.fetch!(index, s), 0, p && Map.fetch!(index, p)}
    Indexed.evaluate(states, [session], work)
  end

  defp native_row({:error, _} = error, _), do: error

  defp native_row({:ok, packed, rate, _known, _passed, _margins}, session) do
    <<range::float-64, elevation::float-64, sun::float-64, off::float-64, dx::float-64,
      dy::float-64, dz::float-64, nx::float-64, ny::float-64, nz::float-64, specular::float-64,
      shadow::float-64, incidence::float-64, ground::float-64, diameter::float-64,
      power::float-64, irradiance::float-64, em::float-64, limb::float-64, im::float-64>> = packed

    scene = %{
      slant_range_km: range,
      elevation_deg: elevation,
      target_sun_elevation_deg: sun,
      off_nadir_deg: off,
      target_direction: {dx, dy, dz},
      spacecraft_sunlit?: shadow >= 0
    }

    row =
      finish_row(
        scene,
        if(specular >= 0, do: {nx, ny, nz}),
        rate,
        session,
        {incidence, ground, diameter, power, irradiance, im}
      )

    {:ok,
     Map.put(row, "geometry_margins", %{
       "specular" => specular,
       "shadow" => shadow,
       "elevation" => em,
       "limb" => limb
     })}
  end

  defp optics(scene, n, session) do
    cosine = if n, do: max(0, Vector3.dot(n, scene.sun_direction)), else: 0.0
    incidence = SphericalScene.degrees(:math.acos(SphericalScene.clamp(cosine)))
    ground_cosine = max(0.0, :math.sin(SphericalScene.radians(scene.elevation_deg)))

    diameter_m =
      2 * scene.slant_range_km * 1000 *
        :math.tan(SphericalScene.radians(session.solar_angle) / 2)

    radius_m = diameter_m / 2
    beam_area_m2 = :math.pi() * (radius_m * radius_m)

    power_w =
      session.solar_flux * session.area * cosine * session.reflectivity * session.transmission

    # Report physically available power only while the ideal point-Sun is visible.
    power_w = if scene.spacecraft_sunlit?, do: power_w, else: 0.0
    irradiance = power_w * ground_cosine / beam_area_m2

    r = session.target_radius
    {a, b} = if session.bias_slope < 0, do: {r, r * ground_cosine}, else: {r * ground_cosine, r}

    fraction =
      __MODULE__.Overlap.fraction(
        a,
        b,
        diameter_m / 2000,
        scene.slant_range_km * abs(session.bias_slope)
      )

    {incidence, ground_cosine, diameter_m, power_w, irradiance, irradiance * fraction}
  end

  defp finish_row(
         scene,
         n,
         rate,
         session,
         {incidence, ground_cosine, diameter_m, power_w, irradiance, contribution}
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
      [session.dimension <= 0.05 * diameter_m, session.dimension / diameter_m, 0.05]
    ]

    # Retain optical evidence separately from the geometric checks.
    extra = [
      scene.slant_range_km,
      scene.off_nadir_deg,
      Tuple.to_list(scene.target_direction),
      if(n, do: Tuple.to_list(n)),
      power_w,
      major_km,
      minor_km,
      irradiance,
      ground_cosine,
      contribution
    ]

    row = %{"values" => values, "extra" => extra, "feasible" => Enum.all?(values, &hd/1)}
    # Division can round a ratio across the limit even at exact dimensional equality.
    limit = 0.05 * diameter_m

    if session.dimension <= limit != session.dimension / diameter_m <= 0.05,
      do: Map.put(row, "small_mirror_margin", (limit - session.dimension) / diameter_m),
      else: row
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
    {"small_mirror_approximation", :max, "ratio"}
  ]

  @event_specs [
    {"solar_image_above_tangent_horizon", "deg", 1.0e-9, true},
    {"minimum_elevation_deg", "deg", 1.0e-9},
    {"maximum_target_sun_elevation_deg", "deg", 1.0e-9},
    {"spacecraft_sunlit", "km", 1.0e-8},
    {"specular_geometry", "1", 1.0e-14},
    {"maximum_mirror_incidence_deg", "deg", 1.0e-9},
    {"tracking_rate_known", "1", 0},
    {"maximum_tracking_rate_deg_s", "deg/s", 1.0e-9},
    {"small_mirror_approximation", "ratio", 1.0e-12}
  ]

  @doc "Column names, units and event tolerances, in mask-bit and margin-buffer order."
  def margin_columns do
    Enum.map(@event_specs, fn spec -> {elem(spec, 0), elem(spec, 1), elem(spec, 2)} end)
  end

  @doc false
  def search_columns! do
    layout = Enum.map(@layout, fn {id, comparison, _} -> {id, comparison == :strict_min} end)

    specs =
      Enum.map(@event_specs, fn
        {id, _, _, strict} -> {id, strict}
        {id, _, _} -> {id, false}
      end)

    strict_columns = for {{_, true}, i} <- Enum.with_index(specs), do: i

    unless Functions.margin_condition() == :nonnegative and length(specs) == 9 and
             specs === layout and strict_columns == [0] do
      raise ArgumentError, "illumination event columns disagree with native search ABI"
    end

    margin_columns()
  end

  @doc "Coordinate and layout identity for an indexed illumination evaluation."
  defdelegate batch_descriptor(session), to: Indexed

  @doc """
  Evaluates up to 4096 ordered {state, site, previous_state_or_nil} index triples.
  States and prepared site sessions share a descriptor. Each result carries its work-list
  index, status, producing backend and two bitmasks. Margins are big-endian f64 values
  in margin_columns/0 order. Request detailed evidence with a list of work indices.
  """
  def evaluate_indexed(descriptor, states, sessions, work, evidence_indices \\ []) do
    Indexed.run(
      descriptor,
      states,
      sessions,
      work,
      evidence_indices,
      &reference_prepared/3,
      fn result, session ->
        {:ok, row} = native_row(result, session)
        full_row(row)
      end
    )
  end

  @doc false
  def reference_prepared(current, previous, session) do
    with {:ok, cur} <- prepared_geometry(current, session),
         {:ok, prev} <- if(previous, do: prepared_geometry(previous, session), else: {:ok, nil}),
         {:ok, row} <- reference_row(cur, prev, session) do
      reference_margins(
        row,
        row["geometry_margins"]["shadow"],
        row["geometry_margins"]["specular"]
      )
    end
  end

  defp reference_row({g, n, epoch, metrics, shadow, specular}, prev, session) do
    case prev do
      {_, _, before, _, _, _} when before >= epoch ->
        {:error, :invalid_prior_geometry}

      _ ->
        rate =
          if prev && n, do: SphericalScene.tracking_rate(elem(prev, 1), n, epoch, elem(prev, 2))

        row = finish_row(g, n, rate, session, metrics)
        {:ok, Map.put(row, "geometry_margins", %{"shadow" => shadow, "specular" => specular})}
    end
  end

  defp prepared_geometry(
         <<x::float-64, y::float-64, z::float-64, sx::float-64, sy::float-64, sz::float-64,
           epoch::float-64, a::float-64, b::float-64, c::float-64, d::float-64, e::float-64,
           f::float-64, g::float-64, h::float-64, i::float-64>>,
         session
       ) do
    p = {x, y, z}
    sun = {sx, sy, sz}
    env = %{to_fixed: {{a, b, c}, {d, e, f}, {g, h, i}}}
    fixed_geometry(p, sun, epoch, env, session)
  end

  defp fixed_geometry(p, sun, epoch, env, session) do
    {_, origin, radius} = session.prepared_site

    if p == origin or Vector3.norm(p) <= radius do
      {:error, :invalid_current_geometry}
    else
      {:ok, scene} = SphericalScene.geometry(p, sun, session.prepared_site)
      n = normal(scene)
      metrics = optics(scene, n, session)
      shadow = scene.point_sun_margin_km
      specular = Vector3.norm(Vector3.add(sun, scene.target_direction)) - 1.0e-12
      scene = %{scene | target_direction: SphericalScene.inertial(env, scene.target_direction)}
      {:ok, {scene, n && SphericalScene.inertial(env, n), epoch, metrics, shadow, specular}}
    end
  end

  defp reference_margins(row, shadow, specular) do
    {known, passed, values} =
      Enum.zip(@layout, row["values"])
      |> Enum.with_index()
      |> Enum.reduce({0, 0, []}, fn {{{_, sense, _}, [pass, actual, limit]}, i}, {k, b, ms} ->
        value =
          case i do
            3 ->
              shadow

            4 ->
              specular

            6 ->
              if pass, do: 1.0

            8 ->
              Map.get(row, "small_mirror_margin", limit - actual)

            _ when is_number(actual) and is_number(limit) ->
              if sense == :max, do: limit - actual, else: actual - limit

            _ ->
              nil
          end

        bit = Bitwise.bsl(1, i)

        {if(is_nil(value), do: k, else: k + bit), if(pass and value != nil, do: b + bit, else: b),
         [value || 0.0 | ms]}
      end)

    margins = for v <- Enum.reverse(values), into: <<>>, do: <<v::float-64>>
    {:ok, known, passed, margins, fn -> full_row(row) end}
  end

  defp full_row(row) do
    checks = Enum.zip_with(@layout, row["values"], &row_check(&1, &2, row))

    [range, off_nadir, direction, normal, power, major, minor, irradiance, _, contribution] =
      row["extra"]

    [
      [_, elevation, _],
      _,
      [_, sun, _],
      [lit, _, _],
      _,
      [_, incidence, _],
      _,
      [_, rate, _],
      _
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
      "region_mean_irradiance_w_m2" => contribution,
      "nominal_irradiance_w_m2" => irradiance
    }

    %Evaluation{checks: checks, metrics: metrics}
  end

  defp row_check({"small_mirror_approximation", _, _} = column, values, %{
         "small_mirror_margin" => margin
       }),
       do: Map.put(check(column, values), "margin", margin)

  defp row_check(column, values, _row), do: check(column, values)

  defp check({id, nil, nil}, [passed, actual, limit]),
    do: Support.check(id, passed, actual, limit)

  defp check({id, sense, unit}, [passed, actual, limit]),
    do: Support.check(id, passed, actual, limit, sense, unit)

  for {descriptor, index} <- Enum.with_index(@layout) do
    defp lookup(sample, unquote(elem(descriptor, 0))) do
      check =
        row_check(
          unquote(Macro.escape(descriptor)),
          Enum.at(sample["values"], unquote(index)),
          sample
        )

      if Map.has_key?(check, "margin") and is_nil(check["margin"]),
        do: %{check | "margin" => :null},
        else: check
    end
  end

  defp failed_ids(%{"feasible" => true}), do: []

  defp failed_ids(row) do
    for {{id, _, _}, [false, _, _]} <- Enum.zip(@layout, row["values"]), do: id
  end

  @doc false
  def endpoint(
        <<0, known::16, passed::16, geometry::binary-size(160), rate::float, _::binary>>,
        session,
        t
      ) do
    {:ok, row} =
      native_row({:ok, geometry, if(bit?(known, 7), do: rate), known, passed, <<>>}, session)

    Map.put(decode(row), "epoch_s", t)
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
  def compact_opportunity(%{backend: {:native, 9}} = session, source, lookback, batch?) do
    scalar = fn state, prior, session -> compact_native(Indexed.one(state, prior, session)) end

    batch = fn pairs, session ->
      {:items, Enum.map(native_pairs(pairs, session), &compact_native/1)}
    end

    evaluation =
      Functions.observation_function(
        session,
        source,
        lookback,
        scalar,
        if(batch?, do: batch),
        fn row -> {:ok, 1, nil, row} end
      )

    {specs, _} = constraints(session)
    lookup = fn row, id -> indexed_check(row, id, session) end
    # Supply signed margins from the same row to nested calls and guarded grid checks.
    functions =
      for {spec, i} <- Enum.with_index(specs) do
        id = elem(spec, 0)
        project = &indexed_margin(&1, id, i)

        [function] =
          Functions.from_observation(
            evaluation,
            lookback,
            [spec],
            %{
              id => fn _, row, _ -> project.(row) end
            },
            lookup
          )

        %{function | observation_projection: {evaluation.id, evaluation.evaluate, project}}
      end

    decode = fn row ->
      geometry = for v <- row["geometry"], into: <<>>, do: <<v::float-64>>
      rate = if is_number(row["rate"]), do: row["rate"]
      {:ok, full} = native_row({:ok, geometry, rate, row["known"], row["passed"], <<>>}, session)
      decode(full)
    end

    failures = fn row ->
      for {{id, _, _}, i} <- Enum.with_index(@layout), not bit?(row["passed"], i), do: id
    end

    {:ok, evaluation, functions, lookup, decode, failures}
  end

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

  defp compact_native({:error, _} = error), do: error

  defp compact_native({:ok, geometry, rate, known, passed, margins}) do
    {:ok,
     %{
       "geometry" => for(<<v::float-64 <- geometry>>, do: v),
       "margins" => for(<<v::float-64 <- margins>>, do: v),
       "rate" => rate,
       "known" => known,
       "passed" => passed,
       "feasible" => passed == 0x1FF
     }}
  end

  defp bit?(mask, index), do: Bitwise.band(mask, Bitwise.bsl(1, index)) != 0

  defp indexed_margin(row, id, i) do
    if bit?(row["known"], i) do
      metadata =
        case i do
          3 -> %{"model" => "point_sun_cylindrical_shadow_margin"}
          6 -> %{"guard" => "prerequisite_known"}
          _ -> %{}
        end

      {:ok, Enum.at(row["margins"], i), nil, Map.put(metadata, "check_id", id)}
    else
      reason =
        case i do
          6 -> :constraint_prerequisite_unavailable
          _ -> :constraint_margin_unavailable
        end

      {:unknown, reason}
    end
  end

  for {descriptor, i} <- Enum.with_index(@layout) do
    defp indexed_check(row, unquote(elem(descriptor, 0)), session) do
      i = unquote(i)
      passed = bit?(row["passed"], i)
      {actual, limit} = indexed_limits(i, row, session, passed)
      check = check(unquote(Macro.escape(descriptor)), [passed, actual, limit])
      check = if i == 8, do: Map.put(check, "margin", Enum.at(row["margins"], 8)), else: check

      if Map.has_key?(check, "margin") and is_nil(check["margin"]),
        do: %{check | "margin" => :null},
        else: check
    end
  end

  defp indexed_limits(0, row, s, _), do: {Enum.at(row["geometry"], 1), s.solar_angle / 2}
  defp indexed_limits(1, row, s, _), do: {Enum.at(row["geometry"], 1), s.min_elevation}
  defp indexed_limits(2, row, s, _), do: {Enum.at(row["geometry"], 2), s.max_sun_elevation}
  defp indexed_limits(i, _, _, passed) when i in [3, 4, 6], do: {passed, true}
  defp indexed_limits(5, row, s, _), do: {Enum.at(row["geometry"], 12), s.max_incidence}
  defp indexed_limits(7, row, s, _), do: {row["rate"], s.max_rate}
  defp indexed_limits(8, row, s, _), do: {s.dimension / Enum.at(row["geometry"], 14), 0.05}

  defp constraints(session) do
    signed = fn name ->
      fn _, sample, check ->
        {:ok, get_in(sample, ["geometry_margins", name]) || check["margin"], nil, %{}}
      end
    end

    overrides = %{
      "solar_image_above_tangent_horizon" => signed.("limb"),
      "minimum_elevation_deg" => signed.("elevation"),
      "spacecraft_sunlit" =>
        geometric_margin(session, "shadow", %{"model" => "point_sun_cylindrical_shadow_margin"}),
      "specular_geometry" => geometric_margin(session, "specular", %{})
    }

    {@event_specs, overrides}
  end

  defp geometric_margin(session, name, metadata) do
    fn
      _, %{"geometry_margins" => %{^name => margin}}, _ ->
        {:ok, margin, nil, metadata}

      state, _, _ ->
        # Full diagnostics retain the public checks and metrics. Reuse the selected
        # backend for the continuous margin omitted from a Boolean check.
        with {:ok, row} <- numerical_row(state, nil, session) do
          {:ok, Map.fetch!(row["geometry_margins"], name), nil, metadata}
        end
    end
  end

  def normal(scene) do
    vector = Vector3.add(scene.sun_direction, scene.target_direction)
    norm = Vector3.norm(vector)
    if norm < 1.0e-12, do: nil, else: Vector3.scale(vector, 1.0 / norm)
  end

  @impl true
  def replay_safe_pointing?(%{scene: scene}),
    do: Orbital.Astro.Environment.Provider.deterministic?(scene)

  def replay_safe_pointing?(_), do: false

  @impl true
  def evaluate_attitude(state, prior, session, point) do
    with {:ok, row} <- evaluate(state, prior, session),
         {:ok, scene} <- SphericalScene.at_prepared(session.scene, state, session.prepared_site) do
      axis = Orbital.Attitude.Alignment.boresight(point["body_to_payload_quaternion"])
      target = normal(scene)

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
    Orbital.Attitude.Law.mounted({:bisector, :sun, :site}, config, session.scene)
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
