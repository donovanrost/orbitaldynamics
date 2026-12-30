defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray do
  @moduledoc "Fixed and joint-driven panels with cosine incidence and explicit point-Sun or finite-Sun illumination."
  @behaviour Orbital.MissionAnalysis.Resource.Generation
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Foundation.Frame
  alias Orbital.MissionAnalysis.Support
  alias Orbital.Foundation.Arguments
  alias Orbital.Astro.SphericalScene
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.Quaternion, as: Q

  alias __MODULE__.{Drive, Electrical, Rating, Shadow}

  @doc false
  def solar_contacts(refinement, asset, %{scene: scene} = solar, source) do
    alias Orbital.MissionAnalysis.{Native, Screening}

    with true <- Native.available?(),
         true <- source.start.scale == :utc and Frame.compatible?(source.frame, scene.frame),
         %Orbital.Astro.Trajectory{} = prepared <-
           Screening.trajectory(
             refinement,
             asset,
             scene,
             Orbital.Foundation.Epoch.to_seconds(source.start),
             Orbital.Foundation.Epoch.to_seconds(source.stop)
           ) do
      radii = {solar.solar_radius * 1.0, scene.body.equatorial_radius_km * 1.0}
      c = solar.search

      contact_search(solar, source, fn times, tolerance ->
        controls =
          {c["time_tolerance_s"] * 1.0, c["max_iterations"], c["max_evaluations"],
           tolerance * 1.0}

        grid = for t <- times, into: <<>>, do: <<t::float-native>>

        Native.KernelV11.solar_contacts(
          Orbital.Astro.Trajectory.handle(prepared),
          grid,
          radii,
          controls
        )
      end)
    else
      _ -> :fallback
    end
  rescue
    _ in [ArgumentError, ArithmeticError, ErlangError] -> :fallback
  end

  def id, do: "mission_analysis.resource_generation.solar_array"

  @doc "Binding inputs and limits of this model for component fidelity reports."
  def fidelity_declaration,
    do: %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "body_fixed_solar_array_v1"},
      "validation_record" => id() <> ".body_fixed_solar_array_v1",
      "component_kinds" => ["solar_panel"],
      "binding_parameters" => %{
        "area_m2" => %{
          "unit" => "m2",
          "required" => true,
          "property" => "area_m2",
          "description" => "Panel assembly area used for incident power."
        },
        "efficiency" => %{
          "unit" => "1",
          "required" => true,
          "property" => "efficiency",
          "description" =>
            "Constant conversion efficiency referenced to the declared assembly area."
        }
      },
      "not_represented" => [
        %{
          "id" => "temperature",
          "description" => "Panel efficiency is constant with temperature.",
          "properties" => ["temperature_coefficient"],
          "conditions" => ["temperature"]
        },
        %{
          "id" => "degradation",
          "description" => "Panel characteristics do not vary with age.",
          "properties" => ["degradation_rate"],
          "conditions" => []
        },
        %{
          "id" => "electrical",
          "description" =>
            "The power calculation omits current-voltage curves and maximum power point tracking.",
          "properties" => ["iv_curve", "mppt_efficiency"],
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

  def rated_declarations do
    base = fidelity_declaration()

    for basis <- ~w(cell assembly) do
      parameters =
        for {name, unit} <-
              [{"gamma_pmp_per_k", "1/K"}, {"wiring", "1"}, {"mismatch", "1"}] ++
                if(basis == "cell", do: [{"packing", "1"}], else: []),
            into: base["binding_parameters"] do
          {name,
           %{
             "unit" => unit,
             "property" => name,
             "required" => name == "packing",
             "description" => "Photovoltaic rating parameter #{name}."
           }}
        end

      limits =
        Enum.reject(base["not_represented"], &(&1["id"] in ~w(temperature degradation))) ++
          [
            %{
              "id" => "optical_and_thermal_response",
              "description" =>
                "No cover-glass response, spectral mismatch, thermal transients, angular response beyond cosine or irradiance variability beyond distance scaling.",
              "properties" => [],
              "conditions" => []
            }
          ]

      %{
        base
        | "model" => %{"id" => id(), "variant" => "rated_#{basis}_v2"},
          "validation_record" => id() <> ".rated_#{basis}_v2",
          "binding_parameters" =>
            put_in(
              parameters,
              ["efficiency", "description"],
              "#{basis}-area conversion efficiency at the recorded AM0 reference conditions."
            ),
          "not_represented" => limits
      }
    end
  end

  def prepare(asset, context, c) do
    electrical? = is_map(c) and Map.has_key?(c, "electrical")
    shaded = electrical? and Map.has_key?(c, "structure")

    if shaded and not is_map(c["event_search"]),
      do: raise(ArgumentError, "structural shading requires event_search")

    extra = if shaded, do: ~w(structure group_illumination), else: []
    variant = if electrical?, do: ~w(electrical), else: ~w(bus_efficiency)

    rated =
      if electrical?,
        do: [],
        else: ~w(max_array_input_w solar_array_temperature_k life_losses array_age_years)

    Support.fields!(
      c,
      ~w(kind panels shadow_model) ++
        variant ++
        extra ++
        Map.keys(
          Map.take(
            c,
            ~w(array_commands solar_irradiance_w_m2 irradiance solar_distance_km) ++ rated
          )
        ) ++
        if(c["shadow_model"] == "finite_sun",
          do: ~w(solar_radius_km event_search),
          else: if(shaded, do: ["event_search"], else: [])
        ),
      "solar array"
    )

    unless c["kind"] == "solar_array" and
             c["shadow_model"] in ["cylindrical_point_sun", "finite_sun"],
           do: raise(ArgumentError, "explicit solar_array and supported shadow model required")

    {flux, ref_distance} = irradiance!(c)
    unless electrical?, do: nullable!(c["bus_efficiency"], "solar bus efficiency", 0, 1)

    if Map.has_key?(c, "max_array_input_w"),
      do: nullable!(c["max_array_input_w"], "array input limit", 0, 1.0e12)

    unless is_list(c["panels"]) and length(c["panels"]) in 1..32,
      do: raise(ArgumentError, "1..32 explicit solar panels required")

    {panels, ratings} =
      Enum.map(c["panels"], fn p ->
        keys =
          if electrical?,
            do: ["strings"],
            else: ["efficiency"] ++ Map.keys(Map.take(p, ["rating"]))

        Support.fields!(
          p,
          ~w(id area_m2 normal_body) ++
            keys ++
            if(shaded, do: ~w(origin_body_m in_plane_body outline_m), else: []) ++
            Map.keys(Map.take(p, ["drive"])),
          "solar panel"
        )

        Arguments.id!(p["id"])
        nullable!(p["area_m2"], "panel area", 0, 1.0e8)
        unless electrical?, do: nullable!(p["efficiency"], "panel efficiency", 0, 1)

        normal =
          if p["normal_body"] == :null,
            do: :unknown,
            else: Arguments.unit!(p["normal_body"], "panel body normal")

        {area, rating} = if electrical?, do: {nil, nil}, else: Rating.derive(p, c)
        {%{id: p["id"], area: p["area_m2"], effective_area: area, normal: normal}, rating}
      end)
      |> Enum.unzip()

    if length(Enum.uniq_by(panels, & &1.id)) != length(panels),
      do: raise(ArgumentError, "duplicate solar panel IDs")

    drives =
      for {p, panel} <- Enum.zip(c["panels"], panels), Map.has_key?(p, "drive"), into: %{} do
        {panel.id,
         Orbital.Attitude.Articulation.new!(
           panel.normal,
           if(shaded, do: Shadow.drive!(p["drive"]), else: p["drive"])
         )}
      end

    commands = Map.get(c, "array_commands", %{})

    unless is_map(commands) and Map.keys(commands) -- Map.keys(drives) == [],
      do: raise(ArgumentError, "commands require installed array IDs")

    drives =
      Enum.reduce(commands, drives, fn {id, command}, acc ->
        Map.update!(acc, id, fn d ->
          %{d | command: Orbital.Attitude.Articulation.command!(d.joints, command)}
        end)
      end)

    articulated = map_size(drives) > 0
    {light, environment} = prepare_illumination(asset, context, c, ref_distance)
    light = if articulated, do: Map.put(light, :drives, drives), else: light

    {light, ratings} =
      if electrical? do
        {electrical, factors} = Electrical.prepare(c["electrical"], c["panels"], shaded)
        {Map.put(light, :electrical, electrical), factors}
      else
        {light, ratings}
      end

    light = if shaded, do: Map.put(light, :shadow, Shadow.prepare(c, panels, drives)), else: light
    scene = light.scene

    {:ok,
     Map.merge(light, %{
       panels: panels,
       input_limit: c["max_array_input_w"],
       irradiance: flux,
       unknown_panels:
         Enum.any?(
           panels,
           &(&1.area == :null or &1.effective_area == :null or &1.normal == :unknown)
         ),
       bus_efficiency: c["bus_efficiency"]
     }),
     %{
       "model" =>
         cond do
           electrical? -> "electrical_solar_array_v1"
           articulated -> "articulated_solar_array_v1"
           Map.has_key?(c, "max_array_input_w") -> "conditioned_solar_array_v2"
           true -> "body_fixed_solar_array_v1"
         end,
       "configuration" => c,
       "panel_ratings" => ratings,
       "body" => if(scene, do: Atom.to_string(scene.body.name), else: :null),
       "radius_km" => if(scene, do: scene.body.equatorial_radius_km, else: :null),
       "frame" =>
         if(scene,
           do: %{
             "name" => Atom.to_string(scene.frame.name),
             "center" => Atom.to_string(scene.frame.center),
             "orientation" => Atom.to_string(scene.frame.orientation)
           },
           else: :null
         ),
       "time_scale" => if(scene, do: Atom.to_string(scene.time_scale), else: :null),
       "environment" => environment,
       "power_units" => "bus-side W before battery charge efficiency",
       "limits" => [
         if(c["shadow_model"] == "finite_sun",
           do:
             "simultaneous spherical Sun/body; uniform angular-disk overlap; provider or declared Sun range; no limb darkening, atmosphere or light-time",
           else:
             "spherical opaque body, parallel point-Sun rays, binary cylindrical shadow; no penumbra"
         ),
         "visible disk area fraction times center-ray panel cosine is a separable approximation, not a finite-disk projected irradiance integral near panel edges",
         if(shaded,
           do: Enum.join(Shadow.limits(light.shadow), " "),
           else:
             if(articulated,
               do:
                 "Predictive midpoint guidance each replay interval, including eclipse. Singular axes brake to rest. Acceleration and speed limited moves to held targets. No self-shadowing or drive loads.",
               else:
                 "fixed single-sided body-mounted panels; no deployment, hinge, mode-dependent inhibition or self-shadowing"
             )
         ),
         cond do
           shaded ->
             "Static masks multiply geometric transmission. Single diode and fixed drops. No spectral mismatch, controller dynamics, shunt heat or thermal correction for exported power."

           match?(%{electrical: %{channels: [%{direct: true} | _]}}, light) ->
             "Single diode, static masks, fixed drops and direct battery bus. No controller dynamics or shunt heat."

           electrical? ->
             "Single diode, static masks, fixed drops and regulated bus or global tracking. No spectral mismatch, tracker dynamics or thermal correction for exported power."

           true ->
             "rated linear power versus irradiance; constant study temperature and life factors; no IV curve or regulator dynamics"
         end,
         "midpoint power integration; finite-Sun contact search uses the runtime state source with explicit discovery limits; contact brackets do not bound integrated energy error"
       ]
     }}
  end

  @doc false
  def prepare_illumination(asset, context, c, ref_distance) do
    unless c["shadow_model"] in ["finite_sun", "cylindrical_point_sun"],
      do: raise(ArgumentError, "unsupported shadow model")

    if c["shadow_model"] == "finite_sun" do
      Arguments.positive!(c["solar_radius_km"], "solar radius")
    end

    if c["shadow_model"] == "finite_sun" or c["event_search"] do
      Support.fields!(
        c["event_search"],
        ~w(max_check_step_s time_tolerance_s max_iterations max_evaluations),
        "solar contact search"
      )

      Arguments.positive!(c["event_search"]["max_check_step_s"], "solar search step")
      Arguments.positive!(c["event_search"]["time_tolerance_s"], "solar search tolerance")
      integer!(c["event_search"]["max_iterations"], "solar search iterations", 1, 128)
      integer!(c["event_search"]["max_evaluations"], "solar search evaluations", 1, 100_000)

      unless c["event_search"]["time_tolerance_s"] < c["event_search"]["max_check_step_s"],
        do: raise(ArgumentError, "solar tolerance must be below search step")
    end

    scene = if match?(%SphericalScene{}, context), do: context, else: nil

    if scene && asset do
      first = hd(asset.trajectory.states)

      unless Frame.compatible?(scene.frame, first.frame) and scene.time_scale == first.epoch.scale,
        do: raise(ArgumentError, "solar scene frame/time scale must match asset")
    end

    environment =
      if scene, do: scene.environment_provider.describe(scene.environment_config), else: :null

    distance = c["solar_distance_km"]
    needs_range = c["shadow_model"] == "finite_sun" or ref_distance != nil

    bounds =
      if scene && function_exported?(scene.environment_provider, :sun_range_bounds, 1),
        do: scene.environment_provider.sun_range_bounds(scene.environment_config)

    provider_range = bounds != nil

    if distance != nil do
      Arguments.positive!(distance, "Sun distance")

      unless needs_range and not provider_range and distance > (c["solar_radius_km"] || 0),
        do: raise(ArgumentError, "unused, competing or invalid solar distance")
    end

    if needs_range and scene != nil and not provider_range and distance == nil,
      do: raise(ArgumentError, "environment requires an explicit solar distance")

    coverage =
      case environment do
        %{"coverage" => %{"starts_at_s" => a, "ends_at_s" => b}}
        when is_number(a) and is_number(b) ->
          Arguments.number!(a, "solar environment start", -1.0e12, 1.0e12)
          Arguments.number!(b, "solar environment end", -1.0e12, 1.0e12)
          unless b > a, do: raise(ArgumentError, "invalid solar environment coverage")
          {a, b}

        _ ->
          nil
      end

    {%{
       shadow_model: c["shadow_model"],
       solar_radius: c["solar_radius_km"],
       solar_distance: c["solar_distance_km"],
       range_bounds: bounds || {distance, distance},
       search: c["event_search"],
       scene: scene,
       coverage: coverage,
       reference_distance: ref_distance
     }, environment}
  end

  # Geometric eclipse crossings depend on the checked runtime state source; they
  # are not claimed as exact static boundaries by this sampled provider. Known
  # finite environment coverage boundaries are retained to stop at their edges.
  def boundaries(%{coverage: {a, b}}), do: [a, b]
  def boundaries(_), do: []

  @doc """
  Evaluate ordered point inputs, including the first error or unknown result.
  The same provider and evidence rules as `evaluate/2` apply. Point epochs
  may coincide. No times are interpolated or implicit intervals constructed.
  """
  def evaluate_many(inputs, session) when is_list(inputs),
    do: __MODULE__.Batch.evaluate(inputs, session, &evaluate(&1, session))

  def evaluate(input, session), do: evaluate(input, session, nil)
  @doc false
  def evaluate(_input, %{scene: nil}, _), do: {:unknown, :solar_environment_missing}

  def evaluate(input, %{drives: _}, _)
      when not is_map_key(input, :arrays) or not is_map_key(input, :duration_s),
      do: {:unknown, :missing_array_history}

  def evaluate(input, session, light_sample) do
    cond do
      session.coverage == nil ->
        {:unknown, :solar_environment_coverage_unknown}

      outside_coverage?(input, session.coverage) ->
        {:unknown, :solar_environment_outside_coverage}

      session.input_limit == :null or session.irradiance == :null or
        session.bus_efficiency == :null or session.unknown_panels ->
        {:unknown, :solar_configuration_unknown}

      input.epoch_s != Orbital.Foundation.Epoch.to_seconds(input.spacecraft_state.epoch) ->
        {:error, :solar_input_epoch_mismatch}

      not Frame.compatible?(input.pointing.frame, input.spacecraft_state.frame) ->
        {:error, :solar_pointing_frame_mismatch}

      light_sample != nil ->
        {:ok, ray, range, fraction, regime, margin} = light_sample
        panel_power(input, session, ray, flux(session, range), fraction, regime, margin, range)

      true ->
        case SphericalScene.environment_at(session.scene, input.spacecraft_state) do
          {:ok, environment} ->
            generation(input, environment, session)

          {:error, :environment_outside_coverage} ->
            {:unknown, :solar_environment_outside_coverage}

          {:error, {:outside_coverage, _}} ->
            {:unknown, :solar_environment_outside_coverage}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  defp generation(input, environment, s) do
    with {:ok, ray, range, fraction, regime, margin} <-
           illumination(input.spacecraft_state, environment, s) do
      panel_power(input, s, ray, flux(s, range), fraction, regime, margin, range)
    end
  end

  @doc "Solar incidence ray, range, visible fraction, regime and point-Sun margin."
  def illumination(state, environment, s) do
    r = state.position_km
    sun = environment.sun_direction

    {_, _, margin} =
      Orbital.Astro.Environment.Shadow.point_sun_cylinder(
        r,
        sun,
        s.scene.body.equatorial_radius_km
      )

    if s.shadow_model == "finite_sun" do
      with {:ok, g, ray, range} <- finite_geometry(state, environment, s),
           do: {:ok, ray, range, g.metadata["visible_fraction"], g.metadata["regime"], margin}
    else
      ray =
        if s.reference_distance,
          do: ray_to_sun(r, sun_position(environment, s)),
          else: {:ok, sun, nil}

      with {:ok, direction, range} <- ray do
        if margin >= 0,
          do: {:ok, direction, range, 1.0, "none", margin},
          else: {:ok, direction, range, 0.0, "umbra", margin}
      end
    end
  end

  defp irradiance!(%{"irradiance" => block} = c) do
    if Map.has_key?(c, "solar_irradiance_w_m2"), do: raise(ArgumentError, "duplicate irradiance")

    case block do
      %{
        "kind" => "inverse_square",
        "reference_distance_km" => d,
        "reference_irradiance_w_m2" => f
      }
      when map_size(block) == 3 ->
        Arguments.positive!(d, "reference distance")
        Arguments.positive!(f, "reference irradiance")
        {f, d}

      %{"kind" => "fixed", "solar_irradiance_w_m2" => f} when map_size(block) == 2 ->
        irradiance!(%{"solar_irradiance_w_m2" => f})

      _ ->
        raise ArgumentError, "invalid irradiance specification"
    end
  end

  defp irradiance!(c) do
    f = c["solar_irradiance_w_m2"]
    nullable!(f, "solar irradiance", 0, 1.0e8)
    {f, nil}
  end

  defp flux(%{reference_distance: nil, irradiance: f}, _), do: f

  defp flux(s, range) do
    ratio = s.reference_distance / range
    s.irradiance * ratio * ratio
  end

  defp sun_position(%{sun_position_km: position}, _), do: position
  defp sun_position(env, s), do: V.scale(env.sun_direction, s.solar_distance)

  defp ray_to_sun(position, sun) do
    ray = V.subtract(sun, position)
    distance = V.norm(ray)

    if distance > 0,
      do: {:ok, V.scale(ray, 1 / distance), distance},
      else: {:error, :undefined_solar_range}
  end

  # All body normals share the same attitude at a sample. Form the active
  # Hamilton rotation once, then apply three dot products per panel.
  @doc false
  def inertial_panels(panels, q) do
    rotation = body_rotation(q)
    Enum.map(panels, fn p -> {Matrix.rotate(rotation, p.normal), p.effective_area * 1.0} end)
  end

  @doc false
  def body_rotation(q) do
    {w, x, y, z} = Q.new!(q)

    {{1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)},
     {2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)},
     {2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)}}
  end

  # Allow for direction normalization, quaternion products and the finite-disc
  # evaluator's angular comparisons, including nearly tangent configurations.
  @bound_guard 1.0e-10

  @doc "A cone enclosing rays to the entire solar disc from the position envelope."
  def shadow_envelope(s, first, last, far) do
    axis = V.scale(first, 1 / V.norm(first))
    {minimum, _} = s.range_bounds
    disc = if s.shadow_model == "finite_sun", do: far + s.solar_radius, else: 0.0
    # For vectors x,y with |x| >= minimum, normalization changes direction
    # by at most 2 |x-y| / minimum. The interpolated Sun stays on the chord.
    chord = V.norm(V.subtract(last, first))
    delta = 2 * (chord + disc) / minimum + @bound_guard
    {axis, far * delta + @bound_guard * (1 + far), s.scene.body.equatorial_radius_km}
  end

  @doc "True when every ray from a motion ball misses the spherical occulter."
  def fully_lit?({center, reach}, {axis, direction_error_km, radius}) do
    guard = reach + direction_error_km
    V.dot(center, axis) > guard or V.norm(V.cross(center, axis)) > radius + guard
  end

  @doc false
  def terminal_cone({first, last, far}) do
    # All topocentric rays originate in a ball around the chord midpoint.
    # A tangent from the origin bounds their angular displacement.
    center = V.scale(V.add(first, last), 0.5)
    length = V.norm(center)
    radius = (V.norm(V.subtract(first, last)) / 2 + far) / length + @bound_guard

    if radius < 0.45 do
      {V.scale(center, 1 / length), :math.asin(radius) + @bound_guard}
    end
  end

  @doc false
  def terminal_power(%{electrical: _}, _, _),
    do: raise(ArgumentError, "terminal power bounds require rated panels")

  def terminal_power(s, {_, _, far}, floors) do
    {_, maximum} = s.range_bounds
    irradiance = flux(s, (maximum + far) * (1 + @bound_guard)) * (1 - @bound_guard)

    panels =
      Enum.zip_with(s.panels, floors, fn panel, {box, cosine} ->
        %{
          "id" => panel.id,
          "minimum_cosine" => cosine,
          "joint_bounds_deg" => Enum.map(box, &Tuple.to_list/1),
          "minimum_terminal_w" => irradiance * cosine * panel.effective_area
        }
      end)

    watts = Enum.sum_by(panels, & &1["minimum_terminal_w"])
    accepted = if is_number(s.input_limit), do: min(watts, s.input_limit), else: watts
    {panels, accepted * s.bus_efficiency * (1 - @bound_guard)}
  end

  # Cosine response, optical transmission and masks are monotone and at most
  # one. Check the upper flux too, so replay cannot leave the cell envelope.
  def electrical_peak(
        %{electrical: %{bound_peak: peak, cell: c}, range_bounds: {near, farther}} = s,
        far
      )
      when not is_map_key(s, :drives) and is_number(peak) and is_number(s.irradiance) and
             not s.unknown_panels and is_number(near) and near > far and is_number(farther) and
             farther >= near do
    guard = if is_nil(s.reference_distance), do: 1.0, else: 1 + @bound_guard
    if flux(s, near - far) * guard <= c.limit, do: {:ok, peak}, else: :unknown
  end

  def electrical_peak(_, _), do: :unknown

  @doc "Lower bus generation in full sunlight for one fixed inertial pose."
  def fixed_pose_bound(%{shadow: _}, _, _, _, _), do: :unknown

  def fixed_pose_bound(%{electrical: _} = s, q, first, last, far) do
    with {:ok, _} <- electrical_peak(s, far), do: pose_bound(s, q, first, last, far)
  end

  def fixed_pose_bound(%{drives: _}, _, _, _, _),
    do: raise(ArgumentError, "a fixed pose does not bound joint history")

  def fixed_pose_bound(s, q, first, last, far), do: pose_bound(s, q, first, last, far)

  defp pose_bound(s, q, first, last, far) do
    {_, maximum} = s.range_bounds
    distance = (maximum + far) * (1 + @bound_guard)
    irradiance = flux(s, distance) * (1 - @bound_guard)
    rotation = body_rotation(q)

    {panels, power} =
      Enum.map_reduce(s.panels, 0.0, fn p, sum ->
        normal = Matrix.rotate(rotation, p.normal)
        projection = min(V.dot(normal, first), V.dot(normal, last))
        # Covers both topocentric rays and the geocentric fixed-flux model.
        cosine = max(0.0, (projection - far - distance * @bound_guard) / distance)

        {%{"id" => p.id, "minimum_cosine" => cosine},
         if(is_map_key(s, :electrical),
           do: sum,
           else: sum + irradiance * cosine * p.effective_area
         )}
      end)

    result =
      if is_map_key(s, :electrical) do
        Electrical.floor_power(s.electrical, panels, irradiance)
      else
        accepted = if is_number(s.input_limit), do: min(power, s.input_limit), else: power
        %{"minimum_lit_generation_w" => accepted * s.bus_efficiency * (1 - @bound_guard)}
      end

    Map.merge(result, %{
      "panels" => panels,
      "quaternion_wxyz" => q,
      "minimum_irradiance_w_m2" => irradiance,
      "maximum_sun_distance_km" => distance
    })
  end

  defp panel_power(input, s, sun, irradiance, fraction, regime, margin, range) do
    rotation = body_rotation(input.pointing.quaternion)
    sunlit = fraction > 0

    {power_key, panel_to_output} =
      if is_nil(s.input_limit),
        do: {"generation_w", s.bus_efficiency},
        else: {"array_terminal_w", 1}

    {states, evidence} =
      if is_map_key(s, :drives) do
        values =
          for {id, d} <- s.drives, into: %{} do
            {id,
             Drive.step(
               d,
               input.arrays[id],
               input.mode,
               id,
               rotation,
               sun,
               input.duration_s,
               irradiance * fraction,
               input
             )}
          end

        {Map.new(values, fn {id, {_, next, _}} -> {id, next} end), values}
      else
        {nil, nil}
      end

    {panels, total} =
      Enum.map_reduce(s.panels, 0, fn p, sum ->
        driven = evidence && evidence[p.id]
        normal = if driven, do: elem(driven, 0), else: Matrix.rotate(rotation, p.normal)
        cosine = max(-1.0, min(1.0, V.dot(normal, sun)))
        projected = irradiance * max(0.0, cosine)
        incident = projected * p.area

        row = %{
          "id" => p.id,
          "normal_inertial" => Tuple.to_list(normal),
          "incidence_cosine" => cosine,
          "unshadowed_incident_w" => incident
        }

        row = if driven, do: Map.put(row, "drive", elem(driven, 2)), else: row

        if is_map_key(s, :electrical) do
          {row, sum}
        else
          power = fraction * projected * p.effective_area * panel_to_output
          {Map.put(row, power_key, power), sum + power}
        end
      end)

    {panels, array} =
      if is_map_key(s, :shadow),
        do:
          Shadow.apply_masks(
            s.shadow,
            Matrix.rotate(Matrix.transpose(rotation), sun),
            panels,
            s.electrical,
            sunlit
          ),
        else: {panels, s[:electrical]}

    {watts, electrical} =
      cond do
        is_map_key(s, :electrical) ->
          Electrical.evaluate(
            array,
            panels,
            irradiance * fraction,
            Map.get(input, :solar_temperatures, %{}),
            Map.get(input, :full_resource_evidence, false)
          )

        s.input_limit == nil ->
          {total, %{"model" => "body_fixed_solar_array_v1"}}

        true ->
          accepted = min(total, s.input_limit)
          bus = accepted * s.bus_efficiency

          {bus,
           %{
             "model" => "conditioned_solar_array_v2",
             "array_terminal_w" => total,
             "array_clipped_w" => total - accepted,
             "bus_w" => bus
           }}
      end

    unless match?({:battery_bus, _}, watts),
      do: Arguments.number!(watts, "solar bus generation", 0, 1.0e12)

    electrical =
      if states,
        do:
          Map.merge(electrical, %{
            "model" =>
              if(is_map_key(s, :electrical),
                do: electrical["model"],
                else: "articulated_solar_array_v1"
              ),
            "arrays" => states,
            "quaternion_wxyz" => Tuple.to_list(input.pointing.quaternion),
            "solar_range_km" => range || :null
          }),
        else: electrical

    {:ok, watts,
     Map.merge(electrical, %{
       "spacecraft_sunlit" => sunlit,
       "visible_fraction" => fraction,
       "occultation_regime" => regime,
       "shadow_model" => s.shadow_model,
       "shadow_margin_km" => margin,
       "sun_direction_inertial" => Tuple.to_list(sun),
       "panels" => panels
     })}
  catch
    reason when reason in [:solar_operating_envelope, :solar_temperature_missing] ->
      {:unknown, reason}
  end

  @doc false
  def search_boundaries(%{shadow_model: "finite_sun", scene: scene} = session, source)
      when scene != nil do
    contact_search(session, source, nil)
  end

  def search_boundaries(%{shadow_model: "finite_sun"}, _),
    do: {:unknown, "solar_environment_missing"}

  def search_boundaries(%{shadow_model: "cylindrical_point_sun", search: search} = s, source)
      when is_map(search) do
    f =
      Orbital.Events.EventSearch.Function.new!(
        "solar.cylinder",
        fn state ->
          with {:ok, env} <- contact_environment(s.scene, state),
               {:ok, _, _, _, _, margin} <- illumination(state, env, s),
               do: {:ok, margin, nil, %{}}
        end,
        units: "km",
        value_tolerance: 1.0e-9
      )

    run_search(s, source, nil, [f])
  end

  def search_boundaries(_, _), do: {:ok, [], :null}

  @doc false
  def contact_search(%{scene: scene} = session, source, scan) do
    alias Orbital.Events.EventSearch.Function

    functions =
      for {kind, field} <- [{"outer", :outer}, {"umbra", :umbra}, {"antumbra", :antumbra}] do
        Function.new!(
          "solar." <> kind,
          fn state ->
            with {:ok, env} <- contact_environment(scene, state),
                 {:ok, g, _, _} <- finite_geometry(state, env, session) do
              # Environment direction need not supply a derivative. Do not use
              # apparent-rate estimates based on an invented solar velocity.
              {:ok, Map.fetch!(g, field), nil, g.metadata}
            end
          end,
          units: "1",
          value_tolerance: 1.0e-12
        )
      end

    run_search(session, source, scan, functions)
  end

  defp run_search(session, source, scan, functions) do
    c = session.search

    controls = [
      starts_at: source.start,
      ends_at: source.stop,
      max_check_step_s: c["max_check_step_s"],
      time_tolerance_s: c["time_tolerance_s"],
      max_iterations: c["max_iterations"],
      max_evaluations: c["max_evaluations"]
    ]

    result =
      if scan,
        do: Orbital.Events.EventSearch.point_search(source, functions, controls, scan),
        else: Orbital.Events.EventSearch.run(source, functions, controls)

    case result do
      :fallback ->
        :fallback

      {:ok, %{"status" => "complete_under_search_policy"} = report} ->
        points =
          for r <- report["results"],
              e <- r["events"],
              key <- ["bracket_start_s", "epoch_s", "bracket_end_s"],
              do: e[key]

        {:ok, Enum.uniq(points), report}

      {:ok, report} ->
        {:unknown, report}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp contact_environment(scene, state) do
    case SphericalScene.environment_at(scene, state) do
      {:error, :environment_outside_coverage} -> {:unknown, :solar_environment_outside_coverage}
      {:error, {:outside_coverage, _}} -> {:unknown, :solar_environment_outside_coverage}
      result -> result
    end
  end

  defp finite_geometry(state, environment, session) do
    sun_position = sun_position(environment, session)
    sun = %{state | position_km: sun_position, velocity_km_s: {0, 0, 0}}
    body = %{state | position_km: {0, 0, 0}, velocity_km_s: {0, 0, 0}}

    with {:ok, geometry} <-
           Orbital.Events.EventDetectors.Occultations.geometry_states(
             state,
             sun,
             session.solar_radius,
             body,
             session.scene.body.equatorial_radius_km
           ),
         {:ok, ray, range} <- ray_to_sun(state.position_km, sun_position) do
      {:ok, geometry, ray, range}
    end
  end

  defp outside_coverage?(input, {a, b}) do
    Map.get(input, :interval_start_s, input.epoch_s) < a or
      Map.get(input, :interval_end_s, input.epoch_s) > b
  end

  defp integer!(value, label, low, high) do
    unless is_integer(value) and value >= low and value <= high,
      do: raise(ArgumentError, "#{label} must be an integer in range")

    value
  end

  defp nullable!(:null, _, _, _), do: :null
  defp nullable!(v, label, low, high), do: Arguments.number!(v, label, low, high)
end
