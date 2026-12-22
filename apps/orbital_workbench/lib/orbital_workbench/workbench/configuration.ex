defmodule OrbitalWorkbench.Workbench.Configuration do
  @moduledoc "Typed form boundary for the first illumination-study adapter."

  def spacecraft(params, base) do
    config = OrbitalWorkbench.Missions.Conditions.hardware(base)

    config =
      config
      |> Map.put("dry_mass_kg", number!(params, "dry_mass_kg", 1, 100_000))
      |> put_in(["resource_budgets", "energy_wh"], number!(params, "energy_wh", 0, 1_000_000))
      |> put_in(
        ["payloads", "illumination", "mirror_area_m2"],
        number!(params, "mirror_area_m2", 1, 100_000)
      )
      |> put_in(
        ["payloads", "illumination", "mirror_max_dimension_m"],
        number!(params, "mirror_dimension_m", 1, 1000)
      )
      |> put_in(
        ["payloads", "illumination", "reflectivity"],
        number!(params, "reflectivity", 0.01, 1)
      )
      |> put_in(
        ["payloads", "illumination", "max_tracking_rate_deg_s"],
        number!(params, "tracking_rate", 0.001, 100)
      )

    %{name: name!(params), configuration: config}
  end

  def mission(params, craft, template) do
    count = positive_integer!(params, "fleet_size")
    duration = number!(params, "duration_s", 300, 6000)
    cadence = number!(params, "sample_step_s", 5, 60)
    service_duration = number!(params, "service_duration_s", 5, 300)

    if service_duration > duration,
      do: raise(ArgumentError, "Service duration exceeds study horizon")

    spacing_deg = min(2, 360 / count)

    reference = hd(template["assets"])

    orbit =
      Map.merge(
        %{
          "altitude_km" => reference["altitude_km"],
          "node_hour" => reference["local_time_ascending_node_h"]
        },
        params
      )

    configuration =
      OrbitalWorkbench.Catalog.configuration(craft)
      |> Map.update!(
        "payloads",
        &OrbitalWorkbench.Missions.Conditions.payloads(
          &1,
          OrbitalWorkbench.Missions.Conditions.defaults()
        )
      )
      |> Map.put("altitude_km", number!(orbit, "altitude_km", 150, 2000))
      |> Map.put("local_time_ascending_node_h", number!(orbit, "node_hour", 0, 24))

    assets =
      for n <- 1..count do
        configuration
        |> Map.put("id", "spacecraft-#{n}")
        |> Map.put("initial_argument_of_latitude_deg", (n - 1) * spacing_deg)
      end

    request =
      hd(template["requests"])
      |> Map.put("duration_s", service_duration)
      |> Map.put("ends_at_s", template["epoch_s"] + duration)
      |> put_in(["target", "latitude_deg"], number!(params, "latitude_deg", -90, 90))
      |> put_in(["target", "longitude_deg"], number!(params, "longitude_deg", -180, 180))
      |> put_in(
        ["parameters", "site_service", "target", "value"],
        number!(params, "minimum_irradiance", 0, 1000)
      )
      |> put_in(
        ["parameters", "site_service", "region", "radius_km"],
        number!(params, "target_radius_km", 0.01, 100)
      )

    template
    |> Map.merge(%{
      "mission_id" => "workbench_illumination",
      "assets" => assets,
      "requests" => [request],
      "duration_s" => duration,
      "sample_step_s" => cadence,
      "max_step_s" => min(cadence, 10),
      "max_sample_gap_s" => cadence
    })
  end

  @doc "Form values for a saved design, the inverse of `spacecraft/2`."
  def spacecraft_params(c) do
    p = get_in(c, ["payloads", "illumination"]) || %{}

    %{
      "dry_mass_kg" => c["dry_mass_kg"],
      "energy_wh" => get_in(c, ["resource_budgets", "energy_wh"]),
      "mirror_area_m2" => p["mirror_area_m2"],
      "mirror_dimension_m" => p["mirror_max_dimension_m"],
      "reflectivity" => p["reflectivity"],
      "tracking_rate" => p["max_tracking_rate_deg_s"]
    }
  end

  @doc "Form values for an illumination study definition, the inverse of `mission/3`."
  def study_params(%{"mission" => %{"requests" => [request | _]} = mission} = config) do
    %{
      "spacecraft_id" => get_in(config, ["spacecraft_design", "id"]),
      "altitude_km" => hd(mission["assets"])["altitude_km"],
      "node_hour" => hd(mission["assets"])["local_time_ascending_node_h"],
      "fleet_size" => length(mission["assets"]),
      "duration_s" => mission["duration_s"],
      "sample_step_s" => mission["sample_step_s"],
      "latitude_deg" => get_in(request, ["target", "latitude_deg"]),
      "longitude_deg" => get_in(request, ["target", "longitude_deg"]),
      "service_duration_s" => request["duration_s"],
      "minimum_irradiance" => get_in(request, ["parameters", "site_service", "target", "value"]),
      "target_radius_km" => get_in(request, ["parameters", "site_service", "region", "radius_km"])
    }
  end

  def study_params(_), do: %{}

  def name!(params) do
    name = params |> Map.get("name", "") |> String.trim()

    if String.length(name) not in 1..80,
      do: raise(ArgumentError, "Name must contain 1–80 characters")

    name
  end

  defp number!(params, key, low, high) do
    case Float.parse(to_string(params[key] || "")) do
      {value, ""} when value >= low and value <= high ->
        value

      _ ->
        raise ArgumentError, "#{String.replace(key, "_", " ")} must be between #{low} and #{high}"
    end
  end

  defp positive_integer!(params, key) do
    case Float.parse(to_string(params[key] || "")) do
      {value, ""} when value >= 1 ->
        if value != trunc(value), do: raise(ArgumentError, "#{key} must be a whole number")
        trunc(value)

      _ ->
        raise ArgumentError, "#{String.replace(key, "_", " ")} must be a positive whole number"
    end
  end
end
