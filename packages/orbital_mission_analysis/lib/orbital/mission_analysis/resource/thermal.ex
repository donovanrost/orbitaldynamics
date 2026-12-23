defmodule Orbital.MissionAnalysis.Resource.Thermal do
  @moduledoc "One isothermal node with declared heat input and linear effective rejection to a fixed sink. Analytic interval evolution; no radiation/view-factor solver."
  @behaviour Orbital.MissionAnalysis.Resource.Model
  alias Orbital.MissionAnalysis.Path.CheckResult
  alias Orbital.MissionAnalysis.Support
  alias Orbital.Foundation.{Arguments, Quaternion}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionAnalysis.Path.Result

  def id, do: "mission_analysis.resource.thermal"

  @phases Orbital.MissionAnalysis.Resource.Model.phases()

  def prepare(_asset, context, c) do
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
        Support.fields!(solar, ~w(irradiance_w_m2 surfaces shadow_model), "solar absorption")

        unless solar["shadow_model"] == "point_sun" and is_list(solar["surfaces"]) and
                 length(solar["surfaces"]) in 1..32,
               do: raise(ArgumentError, "point_sun and 1..32 surfaces required")

        flux = Arguments.positive!(solar["irradiance_w_m2"], "thermal irradiance")

        surfaces =
          for surface <- solar["surfaces"] do
            Support.fields!(surface, ~w(normal_body area_m2 absorptivity), "thermal surface")
            normal = Arguments.unit!(surface["normal_body"], "thermal surface normal")
            area = Arguments.positive!(surface["area_m2"], "thermal surface area")
            alpha = Arguments.number!(surface["absorptivity"], "absorptivity", 0, 1)
            {normal, area * alpha * flux}
          end

        Map.merge(c, %{scene: context, surfaces: surfaces})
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

  def replay_deterministic?(%{scene: %SphericalScene{} = scene}),
    do: Orbital.Astro.Environment.Provider.deterministic?(scene)

  def replay_deterministic?(_session), do: true

  def initial(c), do: %{"temperature_k" => c["initial_temperature_k"]}
  def boundaries(_), do: []

  def step(state, input, dt, c) do
    case absorption(c, input, dt) do
      {:ok, watts, evidence} -> advance(state, input, dt, c, watts, evidence)
      :unknown -> unknown(state, "thermal_solar_geometry_unknown")
    end
  end

  defp absorption(_, _, dt) when dt == 0, do: {:ok, 0, %{}}

  defp absorption(
         %{scene: %SphericalScene{} = scene, surfaces: surfaces},
         %{spacecraft_state: state, pointing: pointing},
         _
       ) do
    with {:ok, env} <- SphericalScene.environment_at(scene, state) do
      sun = env.sun_direction
      r = state.position_km
      radius = scene.body.equatorial_radius_km
      dark = V.dot(sun, r) < 0 and V.norm(V.cross(sun, r)) < radius
      q = pointing.quaternion
      body_sun = Quaternion.rotate(Quaternion.inverse(q), sun)

      watts =
        if dark,
          do: 0.0,
          else: Enum.sum_by(surfaces, fn {axis, w} -> w * max(0.0, V.dot(axis, body_sun)) end)

      {:ok, watts,
       %{
         "absorbed_solar_w" => watts,
         "sun_inertial" => Tuple.to_list(sun),
         "position_km" => Tuple.to_list(r),
         "radius_km" => radius,
         "quaternion_wxyz" => Tuple.to_list(q)
       }}
    else
      _ -> :unknown
    end
  end

  defp absorption(%{surfaces: _}, _, _), do: :unknown
  defp absorption(_, _, _), do: {:ok, 0, %{}}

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

        result(
          %{"temperature_k" => next},
          min(t, next),
          max(t, next),
          Map.merge(metrics, evidence),
          c
        )
    end
  end

  defp result(next, low, high, metrics, c) do
    checks =
      for {id, margin} <- [
            {"thermal_cold_limit", low - c["minimum_temperature_k"]},
            {"thermal_hot_limit", c["maximum_temperature_k"] - high}
          ],
          do: %CheckResult{
            id: id,
            status:
              if(margin >= 0) do
                :supported
              else
                :violated
              end,
            margin: margin,
            margin_unit: "K"
          }

    {:ok, next, Result.build(checks, metrics)}
  end

  defp unknown(state, reason),
    do:
      {:ok, state,
       Result.build(
         [%CheckResult{id: "thermal_inputs", status: :unknown, details: %{"reason" => reason}}],
         %{}
       )}
end
