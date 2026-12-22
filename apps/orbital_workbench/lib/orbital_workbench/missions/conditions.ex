defmodule OrbitalWorkbench.Missions.Conditions do
  @moduledoc "Fleet-group assumptions applied when a mission instantiates a spacecraft design."
  @mirror ~w(atmospheric_transmission solar_irradiance_w_m2 solar_angular_diameter_deg)
  def defaults,
    do: %{
      "base_load_w" => 0,
      "maneuver_w" => nil,
      "payload_w" => nil,
      "initial_wh" => nil,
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

    h = conditions["initial_momentum_nms"]

    unless is_nil(h) or (is_list(h) and length(h) >= 3 and Enum.all?(h, &is_number/1)),
      do: raise(ArgumentError, "Invalid initial wheel momentum")

    conditions
  end

  def resource(%{"model" => model, "configuration" => cfg} = row, conditions) do
    values =
      case model do
        "thermal" ->
          Map.take(conditions, ~w(initial_temperature_k sink_temperature_k))

        "reaction_wheels" ->
          %{
            "initial_momentum_nms" =>
              conditions["initial_momentum_nms"] ||
                List.duplicate(0, length(cfg["wheel_axes_body"]))
          }

        "battery" ->
          generation = cfg["generation"]

          generation =
            if generation["kind"] == "solar_array",
              do:
                Map.put(generation, "solar_irradiance_w_m2", conditions["solar_irradiance_w_m2"]),
              else: generation

          initial = conditions["initial_wh"] || cfg["capacity_wh"]

          if initial > cfg["capacity_wh"],
            do: raise(ArgumentError, "Initial charge exceeds installed capacity")

          %{"initial_wh" => initial, "generation" => generation}

        _ ->
          %{}
      end

    Map.put(row, "configuration", Map.merge(cfg, values))
  end
end
