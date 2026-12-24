defmodule Orbital.MissionAnalysis.Resource.Thermal do
  @moduledoc "One isothermal node with declared heat input and linear effective rejection to a fixed sink. Analytic interval evolution; no radiation/view-factor solver."
  @behaviour Orbital.MissionAnalysis.Resource.Model
  alias Orbital.MissionAnalysis.Path.CheckResult
  alias Orbital.MissionAnalysis.Support
  alias Orbital.Foundation.{Arguments, Quaternion}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
  alias SolarArray.Drive
  alias Orbital.MissionAnalysis.Path.Result

  def id, do: "mission_analysis.resource.thermal"

  @phases Orbital.MissionAnalysis.Resource.Model.phases()

  def prepare(asset, context, c) do
    Support.fields!(
      c,
      ~w(initial_temperature_k heat_capacity_j_k sink_temperature_k conductance_w_k minimum_temperature_k maximum_temperature_k phase_heat_w) ++
        Map.keys(Map.take(c, ["solar_absorption"])),
      "thermal node"
    )

    for key <-
          ~w(initial_temperature_k heat_capacity_j_k sink_temperature_k minimum_temperature_k maximum_temperature_k) do
      unless c[key] == :null, do: Arguments.number!(c[key], key, 0.000001, 1.0e12)
    end

    unless c["conductance_w_k"] == :null,
      do: Arguments.number!(c["conductance_w_k"], "thermal conductance", 0, 1.0e12)

    if is_number(c["minimum_temperature_k"]) and is_number(c["maximum_temperature_k"]) and
         c["minimum_temperature_k"] > c["maximum_temperature_k"],
       do: raise(ArgumentError, "thermal limits must be ordered")

    unless is_map(c["phase_heat_w"]) and Enum.all?(Map.keys(c["phase_heat_w"]), &(&1 in @phases)),
      do: raise(ArgumentError, "invalid thermal phase heat")

    for {_, q} <- c["phase_heat_w"], q != :null, do: Arguments.number!(q, "phase heat", 0, 1.0e12)

    session =
      if Map.has_key?(c, "solar_absorption") do
        solar = c["solar_absorption"]

        {light, surfaces} = prepare_surfaces(asset, context, solar)
        Map.merge(c, %{scene: light.scene, illumination: light, surfaces: surfaces})
      else
        c
      end

    {:ok, session,
     Map.merge(c, %{
       "model" => "linear_lumped_thermal_v1",
       "integration" => "analytic_piecewise_constant_inputs",
       "state_unit" => "K",
       "mode_fields" => ~w(thermal_heat_w thermal_rejection_w_k),
       "limits" => [
         "one isothermal node; fixed effective sink",
         "linear effective rejection is not a full radiative thermal model",
         "heat is declared independently of electrical power; no automatic conversion"
       ]
     })}
  end

  @doc false
  def prepare_surfaces(asset, context, solar) do
    fields =
      if solar["shadow_model"] == "finite_sun",
        do: ["solar_radius_km"] ++ Map.keys(Map.take(solar, ["solar_distance_km"])),
        else: []

    Support.fields!(
      solar,
      ~w(irradiance_w_m2 surfaces shadow_model event_search) ++ fields,
      "solar absorption"
    )

    unless is_map(solar["event_search"]) and is_list(solar["surfaces"]) and
             length(solar["surfaces"]) in 1..32,
           do: raise(ArgumentError, "solar contact search and 1..32 surfaces required")

    {light, _} = SolarArray.prepare_illumination(asset, context, solar, nil)
    flux = Arguments.positive!(solar["irradiance_w_m2"], "thermal irradiance")

    surfaces =
      for surface <- solar["surfaces"] do
        normal =
          if Map.has_key?(surface, "array") do
            Support.fields!(surface, ~w(array side area_m2 absorptivity), "array surface")

            unless surface["side"] in ["front", "back"],
              do: raise(ArgumentError, "array side must be front or back")

            {:array, Arguments.id!(surface["array"]),
             if(surface["side"] == "front", do: 1, else: -1)}
          else
            Support.fields!(surface, ~w(normal_body area_m2 absorptivity), "thermal surface")
            Arguments.unit!(surface["normal_body"], "thermal surface normal")
          end

        area = Arguments.positive!(surface["area_m2"], "thermal surface area")
        alpha = Arguments.number!(surface["absorptivity"], "absorptivity", 0, 1)
        {normal, area * alpha * flux}
      end

    {light, surfaces}
  end

  def replay_deterministic?(%{scene: %SphericalScene{} = scene}),
    do: Orbital.Astro.Environment.Provider.deterministic?(scene)

  def replay_deterministic?(_session), do: true

  @doc false
  def link(%{session: %{surfaces: surfaces} = s} = model, models) do
    drives =
      for {{:array, id, _}, _} <- surfaces, into: %{} do
        matches =
          for %{
                module: Orbital.MissionAnalysis.Resource.Battery,
                session: %{generation_session: %{drives: ds} = solar}
              } <- models,
              Map.has_key?(ds, id),
              do: solar

        case matches do
          [solar] ->
            keys = [:scene, :shadow_model, :solar_distance, :solar_radius]

            unless Map.take(solar, keys) === Map.take(s.illumination, keys) and
                     (solar.shadow_model == "finite_sun" or
                        is_nil(solar.reference_distance) ==
                          is_nil(s.illumination.reference_distance)) and
                     replay_deterministic?(s),
                   do:
                     raise(
                       ArgumentError,
                       "linked array requires identical deterministic solar rays"
                     )

            {id, solar.drives[id]}

          _ ->
            raise ArgumentError, "missing or ambiguous thermal array #{id}"
        end
      end

    if map_size(drives) > 0 do
      session = Map.put(s, :drives, drives)

      %{
        model
        | session: session,
          initial: model.module.initial(session),
          assumptions:
            Map.put(model.assumptions, "linked_arrays", Map.keys(drives) |> Enum.sort())
      }
    else
      model
    end
  end

  def link(model, _), do: model

  def initial(%{drives: drives} = c),
    do: %{"temperature_k" => c["initial_temperature_k"], "arrays" => Drive.initial(drives)}

  def initial(c), do: %{"temperature_k" => c["initial_temperature_k"]}
  def boundaries(%{illumination: light}), do: SolarArray.boundaries(light)
  def boundaries(_), do: []

  def search_boundaries(%{illumination: %{scene: nil}}, _),
    do: {:unknown, "solar_environment_missing"}

  def search_boundaries(%{illumination: light}, source),
    do: SolarArray.search_boundaries(light, source)

  def search_boundaries(_, _), do: {:ok, [], :null}

  def step(state, input, dt, c) do
    input =
      if is_map_key(state, "arrays"), do: Map.put(input, :arrays, state["arrays"]), else: input

    case absorption(c, input, dt) do
      {:ok, watts, %{"arrays" => arrays} = evidence} ->
        advance(
          %{state | "arrays" => arrays},
          input,
          dt,
          c,
          watts,
          Map.delete(evidence, "arrays")
        )

      {:ok, watts, evidence} ->
        advance(state, input, dt, c, watts, evidence)

      :unknown ->
        unknown(state, "thermal_solar_geometry_unknown")
    end
  end

  defp absorption(_, _, dt) when dt == 0, do: {:ok, 0, %{}}

  defp absorption(c, _, _) when not is_map_key(c, :surfaces), do: {:ok, 0, %{}}

  defp absorption(c, input, dt) do
    with {:ok, values, evidence, _} <- incident(c, input, dt) do
      watts = evidence["visible_fraction"] * Enum.sum(values)
      {:ok, watts, Map.put(evidence, "absorbed_solar_w", watts)}
    end
  end

  @doc false
  def incident(
        %{scene: %SphericalScene{} = scene, illumination: light, surfaces: surfaces} = c,
        %{spacecraft_state: state, pointing: pointing} = input,
        dt
      ) do
    with {:ok, env} <- SphericalScene.environment_at(scene, state),
         {:ok, sun, range, fraction, regime, _} = light_sample <-
           SolarArray.illumination(state, env, light) do
      r = state.position_km
      radius = scene.body.equatorial_radius_km
      q = pointing.quaternion
      body_sun = Quaternion.rotate(Quaternion.inverse(q), sun)

      {linked, extra} =
        if is_map_key(c, :drives) do
          rotation = SolarArray.body_rotation(q)

          values =
            Map.new(c.drives, fn {id, d} ->
              {id,
               Drive.step(
                 d,
                 input.arrays[id],
                 input.mode,
                 id,
                 rotation,
                 sun,
                 dt,
                 c["solar_absorption"]["irradiance_w_m2"] * fraction
               )}
            end)

          {values,
           %{
             "arrays" => Map.new(values, fn {id, {_, next, _}} -> {id, next} end),
             "array_samples" =>
               Map.new(values, fn {id, {n, _, e}} ->
                 {id, Map.put(e, "normal_inertial", Tuple.to_list(n))}
               end)
           }}
        else
          {%{}, %{}}
        end

      values =
        Enum.map(surfaces, fn
          {{:array, id, side}, w} -> w * max(0.0, side * V.dot(elem(linked[id], 0), sun))
          {axis, w} -> w * max(0.0, V.dot(axis, body_sun))
        end)

      {:ok, values,
       Map.merge(extra, %{
         "visible_fraction" => fraction,
         "occultation_regime" => regime,
         "solar_range_km" => range || :null,
         "sun_inertial" => Tuple.to_list(sun),
         "position_km" => Tuple.to_list(r),
         "radius_km" => radius,
         "quaternion_wxyz" => Tuple.to_list(q)
       }), light_sample}
    else
      _ -> :unknown
    end
  end

  def incident(_, _, _), do: :unknown

  defp advance(state, input, dt, c, watts, evidence) do
    t = state["temperature_k"]
    q = get_in(input, [:mode, "parameters", "thermal_heat_w"])
    extra = get_in(input, [:mode, "parameters", "thermal_rejection_w_k"])
    phase = c["phase_heat_w"][input.phase]

    cond do
      Enum.any?(
        ~w(initial_temperature_k heat_capacity_j_k sink_temperature_k conductance_w_k minimum_temperature_k maximum_temperature_k),
        &(c[&1] == :null)
      ) or not is_number(t) ->
        unknown(state, "thermal_parameter_unknown")

      dt == 0 ->
        result(state, t, t, %{}, c)

      q in [nil, :null] or extra in [nil, :null] or phase in [nil, :null] ->
        unknown(state, "thermal_mode_or_phase_unknown")

      true ->
        Arguments.number!(dt, "thermal interval", 0, 1.0e12)

        q =
          Arguments.number!(q, "mode heat", 0, 1.0e12) +
            Arguments.number!(phase, "phase heat", 0, 1.0e12) + watts

        k = c["conductance_w_k"] + Arguments.number!(extra, "mode rejection", 0, 1.0e12)
        capacity = c["heat_capacity_j_k"]
        sink = c["sink_temperature_k"]
        {next, metrics} = evolve(t, q, k, capacity, sink, dt)

        result(
          %{state | "temperature_k" => next},
          min(t, next),
          max(t, next),
          Map.merge(metrics, evidence),
          c
        )
    end
  end

  @doc false
  def evolve(t, q, k, capacity, sink, dt) do
    x = k * dt / capacity

    next =
      cond do
        k == 0 ->
          t + q * dt / capacity

        x < 1.0e-4 ->
          phi = 1 - x / 2 + x * x / 6 - x * x * x / 24 + x * x * x * x / 120
          t + (q - k * (t - sink)) * dt / capacity * phi

        true ->
          decay = :math.exp(-x)
          t * decay + (sink + q / k) * (1 - decay)
      end

    delta = next - t

    metrics = %{
      "heat_input_w" => q,
      "conductance_w_k" => k,
      "minimum_temperature_k" => min(t, next),
      "maximum_temperature_k" => max(t, next),
      "stored_heat_change_j" => capacity * delta,
      "integrated_heat_input_j" => q * dt,
      "integrated_rejected_heat_j" => q * dt - capacity * delta
    }

    {next, metrics}
  end

  defp result(next, low, high, metrics, c) do
    checks =
      for {id, margin} <- [
            {"thermal_cold_limit", low - c["minimum_temperature_k"]},
            {"thermal_hot_limit", c["maximum_temperature_k"] - high}
          ],
          do: check(id, margin)

    {:ok, next, Result.build(checks, metrics)}
  end

  @doc false
  def check(id, margin),
    do: %CheckResult{
      id: id,
      status: if(margin >= 0, do: :supported, else: :violated),
      margin: margin,
      margin_unit: "K"
    }

  defp unknown(state, reason),
    do:
      {:ok, state,
       Result.build(
         [%CheckResult{id: "thermal_inputs", status: :unknown, details: %{"reason" => reason}}],
         %{}
       )}
end
