defmodule OrbitalWorkbench.Missions.Conditions do
  @moduledoc "Fleet-group assumptions applied when a mission instantiates a spacecraft design."
  @mirror ~w(atmospheric_transmission solar_irradiance_w_m2 solar_angular_diameter_deg)
  def defaults,
    do: %{
      "base_load_w" => 0,
      "maneuver_w" => nil,
      "payload_w" => nil,
      "initial_wh" => nil,
      "max_depth_of_discharge" => nil,
      "initial_momentum_nms" => nil,
      "initial_temperature_k" => 295,
      "sink_temperature_k" => 290,
      "atmospheric_transmission" => 0.8,
      "solar_irradiance_w_m2" => 1361,
      "solar_angular_diameter_deg" => 0.53
    }

  def hardware(config) do
    config
    |> Map.drop(~w(id altitude_km local_time_ascending_node_h initial_argument_of_latitude_deg))
    |> then(fn c ->
      if get_in(c, ["payloads", "illumination"]),
        do: update_in(c, ["payloads", "illumination"], &Map.drop(&1, @mirror)),
        else: c
    end)
  end

  def payloads(payloads, conditions) do
    if payloads["illumination"],
      do: Map.update!(payloads, "illumination", &Map.merge(&1, Map.take(conditions, @mirror))),
      else: payloads
  end

  def for_group(group) do
    authored = Map.get(group, "operating_conditions", %{})

    unless is_map(authored) and Map.keys(authored) -- Map.keys(defaults()) == [],
      do: raise(ArgumentError, "Invalid fleet operating conditions")

    conditions = Map.merge(defaults(), authored)

    for name <-
          ~w(base_load_w initial_temperature_k sink_temperature_k solar_irradiance_w_m2 solar_angular_diameter_deg) do
      unless is_number(conditions[name]) and conditions[name] >= 0,
        do: raise(ArgumentError, "Invalid #{name}")
    end

    for name <- ~w(maneuver_w payload_w initial_wh) do
      unless is_nil(conditions[name]) or (is_number(conditions[name]) and conditions[name] >= 0),
        do: raise(ArgumentError, "Invalid #{name}")
    end

    unless is_number(conditions["atmospheric_transmission"]) and
             conditions["atmospheric_transmission"] >= 0 and
             conditions["atmospheric_transmission"] <= 1,
           do: raise(ArgumentError, "Invalid atmospheric transmission")

    depth = conditions["max_depth_of_discharge"]

    unless is_nil(depth) or (is_number(depth) and depth >= 0 and depth <= 1),
      do: raise(ArgumentError, "Depth of discharge must be a fraction from zero to one")

    h = conditions["initial_momentum_nms"]

    unless is_nil(h) or (is_list(h) and length(h) >= 3 and Enum.all?(h, &is_number/1)),
      do: raise(ArgumentError, "Invalid initial wheel momentum")

    conditions
  end

  alias OrbitalWorkbench.Catalog.Intent

  @phases ~w(activity brake hold continuation slew_accelerate slew_cruise slew_decelerate settle ramp_to_tracking)
  def document(compiled, settings, dod) do
    doc = %{
      "schema_contract" => "operating_conditions.v1",
      "id" => "workbench.study",
      "revision" => "1",
      "initial_state" => %{},
      "environment" => %{},
      "loads" => %{},
      "policy" => %{}
    }

    doc =
      Enum.reduce(compiled.hardware["resources"], doc, &resource_inputs(&1, &2, settings, dod))

    doc =
      if compiled.hardware["payloads"]["illumination"] do
        doc
        |> put("environment", "solar_irradiance_w_m2", settings["solar_irradiance_w_m2"], "W/m2")
        |> put(
          "environment",
          "atmospheric_transmission",
          settings["atmospheric_transmission"],
          "1"
        )
        |> put(
          "environment",
          "solar_angular_diameter_deg",
          settings["solar_angular_diameter_deg"],
          "deg"
        )
      else
        doc
      end

    doc =
      if compiled.electrical_loads == %{} do
        doc
      else
        activities =
          Map.new(compiled.electrical_loads, fn {id, e} ->
            [state] = Map.keys(e.states)
            {id, [%{"state" => state, "units" => e.quantity, "fraction" => 1}]}
          end)

        put(
          doc,
          "loads",
          "mode_equipment_states",
          Map.new(~w(standby maneuver payload), &{&1, activities}),
          nil
        )
      end

    Map.put(doc, "revision", Orbital.Artifact.Encoding.content_digest(doc))
  end

  defp put(doc, cat, k, v, u),
    do: put_in(doc, [cat, k], Intent.input(v, u, "Fleet operating assumption"))

  defp resource_inputs(%{"model" => "thermal"}, d, s, _) do
    d
    |> put("initial_state", "initial_temperature_k", s["initial_temperature_k"], "K")
    |> put("environment", "sink_temperature_k", s["sink_temperature_k"], "K")
    |> put("loads", "phase_heat_w", Map.new(@phases, &{&1, 0}), "W")
  end

  defp resource_inputs(%{"model" => "reaction_wheels", "configuration" => c}, d, s, _) do
    d
    |> put(
      "initial_state",
      "initial_momentum_nms",
      s["initial_momentum_nms"] || List.duplicate(0, length(c["wheel_axes_body"])),
      "N.m.s"
    )
    |> put("environment", "disturbance_torque_body_nm", [0, 0, 0], "N.m")
    |> put("policy", "unload_modes", %{}, "N.m")
  end

  defp resource_inputs(%{"model" => "battery", "configuration" => c}, d, s, dod) do
    d =
      d
      |> put("initial_state", "initial_wh", s["initial_wh"] || c["capacity_wh"], "Wh")
      |> put("loads", "phase_load_w", Map.new(@phases -- ["continuation"], &{&1, 0}), "W")

    d =
      cond do
        s["max_depth_of_discharge"] ->
          put(d, "policy", "max_depth_of_discharge", s["max_depth_of_discharge"], "1")

        dod ->
          put_in(d, ["policy", "max_depth_of_discharge"], dod)

        true ->
          d
      end

    if c["generation"] do
      d
      |> put("environment", "shadow_model", "cylindrical_point_sun", nil)
      |> put("environment", "solar_irradiance_w_m2", s["solar_irradiance_w_m2"], "W/m2")
    else
      put(d, "environment", "generation", %{"kind" => "constant", "power_w" => 0}, nil)
    end
  end

  defp resource_inputs(_, d, _, _), do: d
end
